# test/live/Client_test.rb

# Notes:
# 1. These ask TAB itself, through one Chrome, and so want an Australian connection. Run with: rake test:live
# 2. The dates are well inside TAB's history, and 2010-01-01 is before it.

require 'date'

require_relative '../helper'

# Selenium stops chromedriver at exit, so the browser is quit by a handler registered after the browser starts, which runs before Selenium's.
module LiveClient
  def self.client
    @client ||= (
      client = TAB::Client.new
      client.driver
      at_exit{client.shutdown}
      client
    )
  end
end

describe "TAB::Client, against TAB" do
  def client
    LiveClient.client
  end

  def day
    @day ||= client.historical_results_service_racing(jurisdiction: 'VIC', date: Date.new(2026, 12, 2))
  end

  def sandown
    day['meetings'].find{|meeting| meeting['venueMnemonic'] == 'M' && meeting['raceType'] == 'R'}
  end

  it "gets a day's meetings, each with its races" do
    _(day['meetings']).wont_be_empty
    _(sandown['meetingName']).must_equal('SANDOWN')
    _(sandown['races'].first['raceNumber']).must_equal(1)
  end

  it "follows a race's link to its runners, with opening and final fixed win prices" do
    race = client.follow(sandown['races'].first['_links']['self'])
    winner = race['runners'].find{|runner| runner['finishingPosition'] == 1}
    _(winner['runnerName']).must_equal('ROYAL MAXIMUS')
    _(winner['fixedOdds']['returnWinOpen']).must_equal(4)
    _(winner['fixedOdds']['returnWin']).must_equal(6)
  end

  it "gets the same race by its parts" do
    race = client.historical_results_service_racing_races(jurisdiction: 'VIC', date: '2026-12-02', venue_mnemonic: 'M', race_type: 'R', race_number: 1)
    _(race['raceName']).must_equal('SPORTSBET JOCKEY WATCH PLATE')
  end

  it "raises TAB::NotFoundError for a date TAB has no results for" do
    _{client.historical_results_service_racing(jurisdiction: 'VIC', date: '2010-01-01')}.must_raise(TAB::NotFoundError)
  end
end
