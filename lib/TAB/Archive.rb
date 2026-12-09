# TAB/Archive.rb
# TAB::Archive

require 'date'
require 'fileutils'
require 'json'

require_relative './Error'

module TAB
  class Archive
    def add(jurisdiction: nil, date: nil, race_types: nil)
      validate_args(client: @client, directory: @directory, jurisdiction: jurisdiction, date: date)
      tally = {saved: 0, present: 0, not_found: []}
      date = iso8601_date(date)
      meetings = find_or_create_day(jurisdiction, date, tally)&.fetch('meetings')
      race_urls(meetings, race_types).each{|url| add_race(url, tally)} if meetings
      tally
    end

    def dates(jurisdiction: nil)
      validate_args(directory: @directory, jurisdiction: jurisdiction)
      Dir.glob('*/meetings.json', base: File.join(@directory, jurisdiction)).map{|path| Date.iso8601(File.dirname(path))}.sort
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
      find_or_create(day_path(jurisdiction, date), tally){@client.historical_results_service_racing(jurisdiction: jurisdiction, date: date)}
    end

    def race_urls(meetings, race_types)
      urls = meetings.flat_map{|meeting| meeting['races'].map{|race| race['_links']['self']}}.uniq
      race_types ? urls.select{|url| race_types.include?(race_url_parts(url)[:race_type])} : urls
    end

    def race_url_parts(url)
      jurisdiction, _, date, venue_mnemonic, race_type, _, race_number = url.split('/').last(7)
      {jurisdiction:, date:, venue_mnemonic:, race_type:, race_number:}
    end

    def race_path(url)
      parts = race_url_parts(url)
      File.join(@directory, parts[:jurisdiction], parts[:date], "#{parts.values_at(:venue_mnemonic, :race_type, :race_number).join('-')}.json")
    end

    def add_race(url, tally)
      find_or_create(race_path(url), tally){@client.follow(url)}
    end

    def find_or_create(path, tally)
      if File.exist?(path)
        tally[:present] += 1
        find(path)
      else
        body = yield
        write(path, body)
        tally[:saved] += 1
        body
      end
    rescue TAB::NotFoundError
      @logger.warn("Not found: #{path}") if use_logging?
      tally[:not_found] << path
      nil
    end

    def find(path)
      File.exist?(path) ? JSON.parse(File.read(path)) : nil
    end

    def write(path, body)
      FileUtils.mkdir_p(File.dirname(path))
      File.write("#{path}.part", JSON.generate(body))
      File.rename("#{path}.part", path)
    end

    def use_logging?
      !@logger.nil?
    end
  end
end
