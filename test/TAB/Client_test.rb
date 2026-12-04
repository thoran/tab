# test/TAB/Client_test.rb

# Notes:
# 1. No browser and no TAB: each client is given a stand-in driver, which shows the made-up page text given for each URL.
# 2. The request methods are private, each endpoint method being public, so they're called with send.

require 'logger'
require 'stringio'

require_relative '../helper'

describe TAB::Client do
  def url(path)
    "https://api.beta.tab.com.au/v1#{path}"
  end

  # Shows the text given for each URL, and records each URL got.
  def stand_in_driver(pages = {})
    driver = Object.new
    gets = []
    driver.define_singleton_method(:get){|url| gets << url; @url = url}
    driver.define_singleton_method(:gets){gets}
    driver.define_singleton_method(:find_element) do |*|
      body = Object.new
      text = pages.fetch(@url)
      body.define_singleton_method(:text){text}
      body
    end
    driver.define_singleton_method(:quit){@quit = true}
    driver.define_singleton_method(:quit?){!!@quit}
    driver
  end

  def client_for(pages = {}, **args)
    TAB::Client.new(driver: stand_in_driver(pages), request_interval: 0, **args)
  end

  def day_path
    '/historical-results-service/VIC/racing/2026-12-02'
  end

  def race_path
    "#{day_path}/M/R/races/1"
  end

  describe ".new" do
    it "takes the driver, request interval and logger as keywords" do
      driver = stand_in_driver
      logger = Logger.new(StringIO.new)
      client = TAB::Client.new(driver: driver, request_interval: 2, logger: logger)
      _(client.driver).must_equal(driver)
      _(client.request_interval).must_equal(2)
      _(client.logger).must_equal(logger)
    end

    it "waits a second between requests unless told otherwise" do
      _(TAB::Client.new.request_interval).must_equal(1)
    end

    it "yields the client" do
      client = TAB::Client.new{|c| c.request_interval = 3}
      _(client.request_interval).must_equal(3)
    end
  end

  describe "#historical_results_service_racing" do
    it "gets a day's meetings, returning the page's JSON parsed" do
      client = client_for({url(day_path) => JSON.dump({'meetings' => [{'meetingName' => 'SANDOWN'}]})})
      _(client.historical_results_service_racing(jurisdiction: 'VIC', date: '2026-12-02')).must_equal({'meetings' => [{'meetingName' => 'SANDOWN'}]})
      _(client.driver.gets).must_equal([url(day_path)])
    end

    it "takes a Date" do
      client = client_for({url(day_path) => '{"meetings":[]}'})
      client.historical_results_service_racing(jurisdiction: 'VIC', date: Date.new(2026, 12, 2))
      _(client.driver.gets).must_equal([url(day_path)])
    end

    it "takes a Time" do
      client = client_for({url(day_path) => '{"meetings":[]}'})
      client.historical_results_service_racing(jurisdiction: 'VIC', date: Time.new(2026, 12, 2, 23, 30))
      _(client.driver.gets).must_equal([url(day_path)])
    end

    it "takes a date in another ISO 8601 form" do
      client = client_for({url(day_path) => '{"meetings":[]}'})
      client.historical_results_service_racing(jurisdiction: 'VIC', date: '20261202')
      _(client.driver.gets).must_equal([url(day_path)])
    end

    it "refuses a date which isn't one, before starting a browser" do
      client = TAB::Client.new
      error = _{client.historical_results_service_racing(jurisdiction: 'VIC', date: '2026-02-30')}.must_raise(ArgumentError)
      _(error.message).must_equal('2026-02-30 is not a date.')
      _(client.instance_variable_get(:@driver)).must_be_nil
    end

    it "escapes the jurisdiction" do
      client = client_for({url('/historical-results-service/A%2FB/racing/2026-12-02') => '{}'})
      client.historical_results_service_racing(jurisdiction: 'A/B', date: '2026-12-02')
      _(client.driver.gets).must_equal([url('/historical-results-service/A%2FB/racing/2026-12-02')])
    end

    it "names every missing argument at once, before starting a browser" do
      client = TAB::Client.new
      error = _{client.historical_results_service_racing}.must_raise(ArgumentError)
      _(error.message).must_equal('jurisdiction, date are missing.')
      _(client.instance_variable_get(:@driver)).must_be_nil
    end
  end

  describe "#historical_results_service_racing_races" do
    it "gets a race by its meeting's venue mnemonic and race type, and its number" do
      client = client_for({url(race_path) => JSON.dump({'runners' => [{'runnerName' => 'ABYDOS'}]})})
      result = client.historical_results_service_racing_races(jurisdiction: 'VIC', date: Date.new(2026, 12, 2), venue_mnemonic: 'M', race_type: 'R', race_number: 1)
      _(result).must_equal({'runners' => [{'runnerName' => 'ABYDOS'}]})
      _(client.driver.gets).must_equal([url(race_path)])
    end

    it "names every missing argument at once" do
      error = _{TAB::Client.new.historical_results_service_racing_races(jurisdiction: 'VIC')}.must_raise(ArgumentError)
      _(error.message).must_equal('date, venue_mnemonic, race_type, race_number are missing.')
    end
  end

  describe "#follow" do
    it "gets a link a response gives" do
      client = client_for({url(race_path) => '{"runners":[]}'})
      _(client.follow(url(race_path))).must_equal({'runners' => []})
      _(client.driver.gets).must_equal([url(race_path)])
    end

    it "refuses a URL which isn't under TAB's API" do
      client = client_for
      error = _{client.follow('https://example.com/v1/x')}.must_raise(ArgumentError)
      _(error.message).must_equal('https://example.com/v1/x is not under https://api.beta.tab.com.au/v1.')
      _(client.driver.gets).must_be_empty
    end

    it "refuses a host which only begins like TAB's API" do
      _{client_for.follow('https://api.beta.tab.com.au/v1.example.com/x')}.must_raise(ArgumentError)
    end

    it "names a missing URL" do
      _(_{client_for.follow(nil)}.must_raise(ArgumentError).message).must_equal('url is missing.')
    end
  end

  describe "a response" do
    def response_to(text)
      client_for({url(day_path) => text}).historical_results_service_racing(jurisdiction: 'VIC', date: '2026-12-02')
    end

    it "raises TAB::NotFoundError for TAB's NOT_FOUND_ERROR, the code standing for its empty message" do
      text = '{"error":{"code":"NOT_FOUND_ERROR","message":""}}'
      error = _{response_to(text)}.must_raise(TAB::NotFoundError)
      _(error).must_be_kind_of(TAB::Error)
      _(error.code).must_equal('NOT_FOUND_ERROR')
      _(error.message).must_equal('NOT_FOUND_ERROR')
      _(error.body).must_equal(text)
      _(error.to_s).must_equal('TAB::NotFoundError (NOT_FOUND_ERROR): NOT_FOUND_ERROR')
    end

    it "raises TAB::APIError for any other error, with its message" do
      error = _{response_to('{"error":{"code":"OTHER_ERROR","message":"Something"}}')}.must_raise(TAB::APIError)
      _(error.code).must_equal('OTHER_ERROR')
      _(error.message).must_equal('Something')
    end

    it "raises TAB::APIError for a page which isn't JSON, as Chrome's own error page" do
      text = "This site can’t be reached\nERR_HTTP2_PROTOCOL_ERROR"
      error = _{response_to(text)}.must_raise(TAB::APIError)
      _(error.message).must_equal('The response is not JSON.')
      _(error.body).must_equal(text)
    end
  end

  describe "the request interval" do
    # Its clock reads the times given in turn, and its sleeps are recorded rather than taken.
    def client_with_clock(times, request_interval: 1)
      client = TAB::Client.new(driver: stand_in_driver(url(day_path) => '{}'), request_interval: request_interval)
      sleeps = []
      client.define_singleton_method(:now){times.shift}
      client.define_singleton_method(:sleep){|seconds| sleeps << seconds}
      [client, sleeps]
    end

    def request_twice(client)
      2.times{client.historical_results_service_racing(jurisdiction: 'VIC', date: '2026-12-02')}
    end

    it "isn't waited for before the first request" do
      client, sleeps = client_with_clock([10.0])
      client.historical_results_service_racing(jurisdiction: 'VIC', date: '2026-12-02')
      _(sleeps).must_be_empty
    end

    it "is waited out from the end of one request to the start of the next" do
      client, sleeps = client_with_clock([10.0, 10.25, 10.3])
      request_twice(client)
      _(sleeps).must_equal([0.75])
    end

    it "isn't waited for where it has passed already" do
      client, sleeps = client_with_clock([10.0, 11.5, 11.6])
      request_twice(client)
      _(sleeps).must_be_empty
    end
  end

  describe "#shutdown" do
    it "leaves a browser which was given running" do
      driver = stand_in_driver
      TAB::Client.new(driver: driver).shutdown
      _(driver.quit?).must_equal(false)
    end

    it "quits a browser the client started" do
      driver = stand_in_driver
      client = TAB::Client.new
      client.instance_variable_set(:@driver, driver)
      client.instance_variable_set(:@started_driver, true)
      client.shutdown
      _(driver.quit?).must_equal(true)
    end

    it "does nothing where no browser was started" do
      TAB::Client.new.shutdown
    end
  end

  describe "#driver" do
    it "is headless Chrome under a Chrome window's user agent, where none is given" do
      options = TAB::Client.new.send(:driver_options)
      _(options.args).must_equal(['--headless=new', "--user-agent=#{TAB::Client::USER_AGENT}"])
    end

    it "gives a Chrome window's user agent" do
      _(TAB::Client::USER_AGENT).must_match(%r{ Chrome/\d+})
      _(TAB::Client::USER_AGENT).wont_include('Headless')
    end

    it "shows a window where told to, under Chrome's own user agent" do
      options = TAB::Client.new(headless: false).send(:driver_options)
      _(options.args).must_be_empty
    end

    it "takes a user agent, headless" do
      options = TAB::Client.new(user_agent: 'Mozilla/5.0 (Macintosh)').send(:driver_options)
      _(options.args).must_equal(['--headless=new', '--user-agent=Mozilla/5.0 (Macintosh)'])
    end

    it "takes a user agent, showing a window" do
      options = TAB::Client.new(headless: false, user_agent: 'Mozilla/5.0 (Macintosh)').send(:driver_options)
      _(options.args).must_equal(['--user-agent=Mozilla/5.0 (Macintosh)'])
    end
  end

  describe "logging" do
    it "logs each URL got, and an error response as an error" do
      log = StringIO.new
      client = client_for({url(day_path) => '{"error":{"code":"NOT_FOUND_ERROR","message":""}}'}, logger: Logger.new(log))
      _{client.historical_results_service_racing(jurisdiction: 'VIC', date: '2026-12-02')}.must_raise(TAB::NotFoundError)
      _(log.string).must_include("INFO -- : GET #{url(day_path)}")
      _(log.string).must_include('ERROR -- : Error: {"error":{"code":"NOT_FOUND_ERROR","message":""}}')
    end
  end
end
