# TAB/Archive.rb
# TAB::Archive

require 'date'
require 'fileutils'
require 'json'

require_relative './Error'

module TAB
  class Archive
    def add(jurisdiction: nil, date: nil, &choose)
      validate_args(client: @client, directory: @directory, jurisdiction: jurisdiction, date: date)
      tally = {saved: 0, present: 0, not_found: [], other_meeting: []}
      date = iso8601_date(date)
      if meetings = find_or_create_day(jurisdiction, date, tally)&.fetch('meetings')
        chosen_races(meetings, choose).each do |url, race_meetings|
          add_race(url, race_meetings, tally)
        end
      end
      tally
    end

    def dates(jurisdiction: nil)
      validate_args(directory: @directory, jurisdiction: jurisdiction)
      Dir.glob('*/meetings.json', base: File.join(@directory, jurisdiction)).map do |path|
        Date.iso8601(File.dirname(path))
      end.sort
    end

    def day(jurisdiction: nil, date: nil)
      validate_args(directory: @directory, jurisdiction: jurisdiction, date: date)
      find(day_path(jurisdiction, iso8601_date(date)))
    end

    def race(race)
      validate_args(directory: @directory)
      find(race_path(race['_links']['self']))
    end

    attr_accessor\
      :client,
      :directory,
      :logger

    private

    def initialize(client: nil, directory: nil, logger: nil)
      @client = client
      @directory = directory
      @logger = logger
      yield(self) if block_given?
    end

    def validate_args(args)
      missing_args = []
      args.each do |arg_name, value|
        missing_args << arg_name unless value
      end
      return if missing_args.empty?
      aggregate_error = missing_args.join(', ')
      copula = missing_args.count > 1 ? 'are' : 'is'
      raise ArgumentError, "#{aggregate_error} #{copula} missing."
    end

    def iso8601_date(date)
      (date.respond_to?(:to_date) ? date.to_date : Date.iso8601(date.to_s)).iso8601
    rescue Date::Error
      raise ArgumentError, "#{date} is not a date."
    end

    def day_path(jurisdiction, date)
      File.join(@directory, jurisdiction, date, 'meetings.json')
    end

    def find_or_create_day(jurisdiction, date, tally)
      find_or_create(day_path(jurisdiction, date), tally) do
        @client.historical_results_service_racing(jurisdiction: jurisdiction, date: date)
      end
    end

    def chosen_races(meetings, choose)
      meetings.each_with_object(Hash.new{|races, url| races[url] = []}) do |meeting, races|
        meeting['races'].each do |race|
          url = race['_links']['self']
          races[url] << meeting if !choose || choose.call(meeting, race_path(url))
        end
      end
    end

    def race_path(url)
      jurisdiction, _, date, venue_mnemonic, race_type, _, race_number = url.split('/').last(7)
      File.join(@directory, jurisdiction, date, "#{venue_mnemonic}-#{race_type}-#{race_number}.json")
    end

    def add_race(url, meetings, tally)
      path = race_path(url)
      find_or_create(path, tally) do
        race = @client.follow(url)
        listed_meeting?(race, meetings) ? race : skip_other_meeting(race, meetings, path, tally)
      end
    end

    def skip_other_meeting(race, meetings, path, tally)
      @logger.warn("TAB gave a race at #{meeting_name(race)}, not #{meetings.map{|meeting| meeting['meetingName']}.join(' or ')}: #{path}") if use_logging?
      tally[:other_meeting] << path
      nil
    end

    def meeting_name(race)
      race.dig('meeting', 'meetingName')
    end

    def normalised(name)
      name.to_s.upcase.delete('^A-Z')
    end

    def find_or_create(path, tally)
      if File.exist?(path)
        tally[:present] += 1
        find(path)
      else
        create(path, yield, tally)
      end
    rescue TAB::NotFoundError
      @logger.warn("Not found: #{path}") if use_logging?
      tally[:not_found] << path
      nil
    end

    def find(path)
      File.exist?(path) ? JSON.parse(File.read(path)) : nil
    end

    def create(path, body, tally)
      return unless body
      write(path, body)
      tally[:saved] += 1
      body
    end

    def write(path, body)
      FileUtils.mkdir_p(File.dirname(path))
      File.write("#{path}.part", JSON.generate(body))
      File.rename("#{path}.part", path)
    end

    # predicate methods

    def listed_meeting?(race, meetings)
      meetings.any?{|meeting| same_meeting?(race, meeting)}
    end

    def same_meeting?(race, meeting)
      normalised(meeting_name(race)) == normalised(meeting['meetingName'])
    end

    def use_logging?
      !@logger.nil?
    end
  end
end
