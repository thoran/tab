# TAB/Client.rb
# TAB::Client

require 'date'
require 'json'
require 'selenium-webdriver'
require 'uri'

require_relative './Error'

module TAB
  class Client
    API_URL = 'https://api.beta.tab.com.au/v1'
    REQUEST_INTERVAL = 1
    USER_AGENT = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36'

    def historical_results_service_racing(jurisdiction: nil, date: nil)
      validate_args(jurisdiction: jurisdiction, date: date)
      get(path: "/historical-results-service/#{escaped(jurisdiction)}/racing/#{iso8601_date(date)}")
    end

    def historical_results_service_racing_races(jurisdiction: nil, date: nil, venue_mnemonic: nil, race_type: nil, race_number: nil)
      validate_args(jurisdiction: jurisdiction, date: date, venue_mnemonic: venue_mnemonic, race_type: race_type, race_number: race_number)
      get(path: "/historical-results-service/#{escaped(jurisdiction)}/racing/#{iso8601_date(date)}/#{escaped(venue_mnemonic)}/#{escaped(race_type)}/races/#{escaped(race_number)}")
    end

    def follow(url)
      validate_args(url: url)
      raise ArgumentError, "#{url} is not under #{API_URL}." unless url.start_with?("#{API_URL}/")
      request(url)
    end

    def driver
      @driver ||= Selenium::WebDriver.for(:chrome, options: driver_options).tap{@started_driver = true}
    end

    def shutdown
      @driver.quit if @started_driver
    end

    attr_accessor\
      :request_interval,
      :logger

    attr_writer :driver

    private

    def initialize(driver: nil, request_interval: REQUEST_INTERVAL, logger: nil, headless: true, user_agent: nil)
      @headless, @user_agent = headless, user_agent
      @driver = driver
      @request_interval = request_interval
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

    def escaped(segment)
      URI.encode_uri_component(segment.to_s)
    end

    def iso8601_date(date)
      (date.respond_to?(:to_date) ? date.to_date : Date.iso8601(date.to_s)).iso8601
    rescue Date::Error
      raise ArgumentError, "#{date} is not a date."
    end

    def get(path:)
      request("#{API_URL}#{path}")
    end

    def request(url)
      wait_for_turn
      @logger.info("GET #{url}") if use_logging?
      driver.get(url)
      @last_request_at = now
      handle_response(page_text)
    end

    def driver_options
      Selenium::WebDriver::Chrome::Options.new.tap do |o|
        o.add_argument('--headless=new') if @headless
        o.add_argument("--user-agent=#{user_agent}") if user_agent
      end
    end

    def user_agent
      @user_agent || (@headless ? USER_AGENT : nil)
    end

    def use_logging?
      !@logger.nil?
    end

    def wait_for_turn
      return unless @last_request_at
      remaining = @request_interval - (now - @last_request_at)
      sleep(remaining) if remaining > 0
    end

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def page_text
      driver.find_element(tag_name: 'body').text
    end

    def error_class(code)
      case code
      when 'NOT_FOUND_ERROR'; TAB::NotFoundError
      else TAB::APIError
      end
    end

    def parsed(text)
      JSON.parse(text)
    rescue JSON::ParserError
      raise TAB::APIError.new(code: nil, message: 'The response is not JSON.', body: text)
    end

    def handle_response(text)
      body = parsed(text)
      error = body.is_a?(Hash) && body['error']
      return body unless error
      @logger.error("Error: #{text}") if use_logging?
      message = error['message'].to_s.empty? ? error['code'] : error['message']
      raise error_class(error['code']).new(code: error['code'], message: message, body: text)
    end
  end
end
