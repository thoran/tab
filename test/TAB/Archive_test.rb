# test/TAB/Archive_test.rb

# Notes:
# 1. No browser and no TAB: each archive is given a stand-in client, which answers from the made-up results given, and records what it was asked.
# 2. Each test saves into a directory of its own, removed afterwards.

require 'date'
require 'fileutils'
require 'json'
require 'logger'
require 'stringio'
require 'tmpdir'

require_relative '../helper'

describe TAB::Archive do
  def race_url(venue_mnemonic, race_type, race_number)
    "https://api.beta.tab.com.au/v1/historical-results-service/VIC/racing/2026-12-02/#{venue_mnemonic}/#{race_type}/races/#{race_number}"
  end

  # The races' links take the meeting's race type unless another is given, as TAB's can differ.
  def meeting(venue_mnemonic, race_type, race_count, linked_race_type: race_type)
    races = (1..race_count).map{|race_number| {'raceNumber' => race_number, '_links' => {'self' => race_url(venue_mnemonic, linked_race_type, race_number)}}}
    {'meetingName' => "Venue #{venue_mnemonic}", 'venueMnemonic' => venue_mnemonic, 'raceType' => race_type, 'races' => races}
  end

  def results
    {
      'meetings' => [meeting('M', 'R', 2), meeting('B', 'G', 1)]
    }
  end

  # TAB names a race's meeting in capitals; the meetings listed for a day name it in mixed case.
  def race_results(url, meeting_name: "VENUE #{url.split('/')[-4]}")
    {'meeting' => {'meetingName' => meeting_name}, 'runners' => [{'runnerName' => url[/[A-Z]\/races\/\d+\z/]}]}
  end

  # Answers with the day given, or each race by its URL. A URL in not_found, or a day given as nil, raises TAB::NotFoundError. A URL in other_meeting answers with a race at Bordeaux.
  def stand_in_client(day: results, not_found: [], refused: [], other_meeting: [])
    client = Object.new
    asked = []
    not_found_error = TAB::NotFoundError.new(code: 'NOT_FOUND_ERROR', message: 'NOT_FOUND_ERROR', body: '{}')
    refused_error = TAB::APIError.new(code: nil, message: 'The response is not JSON.', body: 'unavailable')
    race_answer = ->(url){other_meeting.include?(url) ? race_results(url, meeting_name: 'Bordeaux Le Bou') : race_results(url)}
    client.define_singleton_method(:asked){asked}
    client.define_singleton_method(:historical_results_service_racing) do |jurisdiction:, date:|
      asked << [jurisdiction, date]
      day or raise not_found_error
    end
    client.define_singleton_method(:follow) do |url|
      asked << url
      raise not_found_error if not_found.include?(url)
      raise refused_error if refused.include?(url)
      race_answer.call(url)
    end
    client
  end

  def saved_files
    Dir.chdir(@directory){Dir['**/*'].select{|path| File.file?(path)}.sort}
  end

  def read(path)
    JSON.parse(File.read(File.join(@directory, path)))
  end

  before do
    @directory = Dir.mktmpdir
  end

  after do
    FileUtils.rm_rf(@directory)
  end

  describe ".new" do
    it "takes the client, directory and logger as keywords" do
      client = stand_in_client
      logger = Logger.new(StringIO.new)
      archive = TAB::Archive.new(client: client, directory: @directory, logger: logger)
      _(archive.client).must_equal(client)
      _(archive.directory).must_equal(@directory)
      _(archive.logger).must_equal(logger)
    end

    it "yields the archive" do
      archive = TAB::Archive.new{|a| a.directory = @directory}
      _(archive.directory).must_equal(@directory)
    end
  end

  describe "#add" do
    it "saves the day's meetings, and each race, under the jurisdiction" do
      archive = TAB::Archive.new(client: stand_in_client, directory: @directory)
      tally = archive.add(jurisdiction: 'VIC', date: '2026-12-02')
      _(saved_files).must_equal(['VIC/2026-12-02/B-G-1.json', 'VIC/2026-12-02/M-R-1.json', 'VIC/2026-12-02/M-R-2.json', 'VIC/2026-12-02/meetings.json'])
      _(read('VIC/2026-12-02/meetings.json')).must_equal(results)
      _(read('VIC/2026-12-02/M-R-2.json')).must_equal(race_results(race_url('M', 'R', 2)))
      _(tally).must_equal({saved: 4, present: 0, not_found: [], other_meeting: []})
    end

    it "takes a Date" do
      client = stand_in_client
      TAB::Archive.new(client: client, directory: @directory).add(jurisdiction: 'VIC', date: Date.new(2026, 12, 2))
      _(client.asked.first).must_equal(['VIC', '2026-12-02'])
      _(saved_files).must_include('VIC/2026-12-02/meetings.json')
    end

    it "names the day as 2026-12-02, whichever ISO 8601 form it's given in" do
      client = stand_in_client
      TAB::Archive.new(client: client, directory: @directory).add(jurisdiction: 'VIC', date: '20261202')
      _(client.asked.first).must_equal(['VIC', '2026-12-02'])
      _(saved_files).must_include('VIC/2026-12-02/meetings.json')
    end

    it "refuses a date which isn't one, asking and saving nothing" do
      client = stand_in_client
      error = _{TAB::Archive.new(client: client, directory: @directory).add(jurisdiction: 'VIC', date: '2/12/2026')}.must_raise(ArgumentError)
      _(error.message).must_equal('2/12/2026 is not a date.')
      _(client.asked).must_be_empty
      _(saved_files).must_be_empty
    end

    it "gives the block each meeting and the path of each of its races" do
      chosen = []
      TAB::Archive.new(client: stand_in_client, directory: @directory).add(jurisdiction: 'VIC', date: '2026-12-02'){|meeting, path| chosen << [meeting['venueMnemonic'], path]}
      _(chosen).must_equal([['M', File.join(@directory, 'VIC/2026-12-02/M-R-1.json')], ['M', File.join(@directory, 'VIC/2026-12-02/M-R-2.json')], ['B', File.join(@directory, 'VIC/2026-12-02/B-G-1.json')]])
    end

    it "saves the races the block chooses alone, asking for no other" do
      client = stand_in_client
      TAB::Archive.new(client: client, directory: @directory).add(jurisdiction: 'VIC', date: '2026-12-02'){|meeting, _| meeting['raceType'] == 'G'}
      _(saved_files).must_equal(['VIC/2026-12-02/B-G-1.json', 'VIC/2026-12-02/meetings.json'])
      _(client.asked).must_equal([['VIC', '2026-12-02'], race_url('B', 'G', 1)])
    end

    it "chooses by the meeting, and names a race by its link, where the link's race type differs from its meeting's" do
      day = {'meetings' => [meeting('V', 'R', 1), meeting('T', 'R', 1, linked_race_type: 'H'), meeting('W', 'H', 1)]}
      archive = TAB::Archive.new(client: stand_in_client(day: day), directory: @directory)
      archive.add(jurisdiction: 'VIC', date: '2026-12-02'){|meeting, _| meeting['raceType'] == 'R'}
      _(saved_files).must_equal(['VIC/2026-12-02/T-H-1.json', 'VIC/2026-12-02/V-R-1.json', 'VIC/2026-12-02/meetings.json'])
    end

    it "saves nothing for a race TAB gives from another meeting, and says so, so as a later run asks for it again" do
      client = stand_in_client(other_meeting: [race_url('M', 'R', 1)])
      tally = TAB::Archive.new(client: client, directory: @directory).add(jurisdiction: 'VIC', date: '2026-12-02')
      _(saved_files).must_equal(['VIC/2026-12-02/B-G-1.json', 'VIC/2026-12-02/M-R-2.json', 'VIC/2026-12-02/meetings.json'])
      _(tally).must_equal({saved: 3, present: 0, not_found: [], other_meeting: [File.join(@directory, 'VIC/2026-12-02/M-R-1.json')]})
    end

    it "logs a race from another meeting" do
      output = StringIO.new
      client = stand_in_client(other_meeting: [race_url('M', 'R', 1)])
      TAB::Archive.new(client: client, directory: @directory, logger: Logger.new(output)).add(jurisdiction: 'VIC', date: '2026-12-02')
      _(output.string).must_include("TAB gave a race at Bordeaux Le Bou, not Venue M: #{File.join(@directory, 'VIC/2026-12-02/M-R-1.json')}")
    end

    it "saves a race whose link two meetings share where it's from either of them" do
      overseas = meeting('G', 'R', 1).merge('meetingName' => 'Gothenburg')
      client = stand_in_client(day: {'meetings' => [overseas, meeting('G', 'R', 1)]})
      tally = TAB::Archive.new(client: client, directory: @directory).add(jurisdiction: 'VIC', date: '2026-12-02')
      _(saved_files).must_equal(['VIC/2026-12-02/G-R-1.json', 'VIC/2026-12-02/meetings.json'])
      _(tally[:other_meeting]).must_be_empty
    end

    it "asks once for a race whose link two meetings share" do
      client = stand_in_client(day: {'meetings' => [meeting('G', 'R', 1), meeting('G', 'R', 1)]})
      tally = TAB::Archive.new(client: client, directory: @directory).add(jurisdiction: 'VIC', date: '2026-12-02')
      _(client.asked.count(race_url('G', 'R', 1))).must_equal(1)
      _(tally).must_equal({saved: 2, present: 0, not_found: [], other_meeting: []})
    end

    it "asks for nothing already saved, reading the day saved for its races" do
      TAB::Archive.new(client: stand_in_client, directory: @directory).add(jurisdiction: 'VIC', date: '2026-12-02'){|meeting, _| meeting['raceType'] == 'R'}
      client = stand_in_client(day: nil)
      tally = TAB::Archive.new(client: client, directory: @directory).add(jurisdiction: 'VIC', date: '2026-12-02')
      _(client.asked).must_equal([race_url('B', 'G', 1)])
      _(tally).must_equal({saved: 1, present: 3, not_found: [], other_meeting: []})
    end

    it "saves nothing for a day TAB has no results for, and says so" do
      tally = TAB::Archive.new(client: stand_in_client(day: nil), directory: @directory).add(jurisdiction: 'VIC', date: '2026-12-02')
      _(saved_files).must_be_empty
      _(tally).must_equal({saved: 0, present: 0, not_found: [File.join(@directory, 'VIC/2026-12-02/meetings.json')], other_meeting: []})
    end

    it "saves the other races where one isn't found, so as a later run asks for that one again" do
      client = stand_in_client(not_found: [race_url('M', 'R', 1)])
      tally = TAB::Archive.new(client: client, directory: @directory).add(jurisdiction: 'VIC', date: '2026-12-02')
      _(saved_files).must_equal(['VIC/2026-12-02/B-G-1.json', 'VIC/2026-12-02/M-R-2.json', 'VIC/2026-12-02/meetings.json'])
      _(tally[:not_found]).must_equal([File.join(@directory, 'VIC/2026-12-02/M-R-1.json')])
    end

    it "logs what isn't found" do
      output = StringIO.new
      client = stand_in_client(not_found: [race_url('M', 'R', 1)])
      TAB::Archive.new(client: client, directory: @directory, logger: Logger.new(output)).add(jurisdiction: 'VIC', date: '2026-12-02')
      _(output.string).must_include("Not found: #{File.join(@directory, 'VIC/2026-12-02/M-R-1.json')}")
    end

    it "stops upon any other error, keeping what was saved and leaving no part of a file" do
      client = stand_in_client(refused: [race_url('M', 'R', 2)])
      archive = TAB::Archive.new(client: client, directory: @directory)
      _{archive.add(jurisdiction: 'VIC', date: '2026-12-02')}.must_raise(TAB::APIError)
      _(saved_files).must_equal(['VIC/2026-12-02/M-R-1.json', 'VIC/2026-12-02/meetings.json'])
    end

    it "names each missing argument before asking TAB" do
      error = _{TAB::Archive.new.add}.must_raise(ArgumentError)
      _(error.message).must_equal('client, directory, jurisdiction, date are missing.')
    end
  end

  describe "reading" do
    before do
      TAB::Archive.new(client: stand_in_client, directory: @directory).add(jurisdiction: 'VIC', date: '2026-12-02')
    end

    let(:archive){TAB::Archive.new(directory: @directory)}

    describe "#dates" do
      it "lists the days saved for the jurisdiction, as Dates in order" do
        FileUtils.mkdir_p(File.join(@directory, 'VIC/2026-11-30'))
        File.write(File.join(@directory, 'VIC/2026-11-30/meetings.json'), JSON.generate(results))
        _(archive.dates(jurisdiction: 'VIC')).must_equal([Date.new(2026, 11, 30), Date.new(2026, 12, 2)])
      end

      it "leaves out a day whose meetings aren't saved" do
        FileUtils.mkdir_p(File.join(@directory, 'VIC/2026-12-01'))
        File.write(File.join(@directory, 'VIC/2026-12-01/M-R-1.json'), '{}')
        _(archive.dates(jurisdiction: 'VIC')).must_equal([Date.new(2026, 12, 2)])
      end

      it "lists none for a jurisdiction with nothing saved" do
        _(archive.dates(jurisdiction: 'NSW')).must_equal([])
      end

      it "names each missing argument" do
        error = _{TAB::Archive.new.dates}.must_raise(ArgumentError)
        _(error.message).must_equal('directory, jurisdiction are missing.')
      end
    end

    describe "#day" do
      it "gives the day's meetings as saved" do
        _(archive.day(jurisdiction: 'VIC', date: '2026-12-02')).must_equal(results)
      end

      it "takes the date as #add does" do
        _(archive.day(jurisdiction: 'VIC', date: Date.new(2026, 12, 2))).must_equal(results)
        _(archive.day(jurisdiction: 'VIC', date: '20261202')).must_equal(results)
      end

      it "gives nil for a day not saved" do
        _(archive.day(jurisdiction: 'VIC', date: '2026-12-03')).must_be_nil
      end

      it "refuses a date which isn't one" do
        error = _{archive.day(jurisdiction: 'VIC', date: '2026-02-30')}.must_raise(ArgumentError)
        _(error.message).must_equal('2026-02-30 is not a date.')
      end

      it "names each missing argument" do
        error = _{TAB::Archive.new.day}.must_raise(ArgumentError)
        _(error.message).must_equal('directory, jurisdiction, date are missing.')
      end
    end

    describe "#race" do
      it "gives a race of the day's meetings as saved" do
        race = archive.day(jurisdiction: 'VIC', date: '2026-12-02')['meetings'].first['races'].last
        _(archive.race(race)).must_equal(race_results(race_url('M', 'R', 2)))
      end

      it "gives nil for a race not saved" do
        _(archive.race({'_links' => {'self' => race_url('M', 'R', 3)}})).must_be_nil
      end

      it "names the missing directory" do
        error = _{TAB::Archive.new.race({'_links' => {'self' => race_url('M', 'R', 1)}})}.must_raise(ArgumentError)
        _(error.message).must_equal('directory is missing.')
      end
    end
  end
end
