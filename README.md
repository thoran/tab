# tab.rb

## Description

A client for TAB's (tab.com.au) historical racing results: a day's meetings, and each race's runners, finishing positions, fixed odds, tote dividends and pools.

## Installation

Add this line to your application's Gemfile:
```ruby
gem 'tab.rb'
```
And then execute:
```shell
$ bundle
```
Or install it yourself as:
```shell
$ gem install tab.rb
```

## Usage

### A day's meetings
```ruby
  require 'tab'

  tab_client = TAB::Client.new
  day = tab_client.historical_results_service_racing(jurisdiction: 'VIC', date: Date.new(2026, 12, 2))
  # => {"meetings" => [{"meetingName" => "SANDOWN", "location" => "VIC", "venueMnemonic" => "M", "raceType" => "R", "meetingDate" => "2026-12-02", "weatherCondition" => ..., "trackCondition" => ..., "races" => [...], ...}, ...]}
  tab_client.shutdown # Quits the browser the client started.
```
The date is a Date, or a String as `'2026-12-02'`. The jurisdiction is TAB's, as `'VIC'` or `'NSW'`. A meeting's `raceType` is `R` for thoroughbreds, `H` for harness and `G` for greyhounds.

### A race
Each race in a day's meetings links to its results:
```ruby
  race_url = day['meetings'].first['races'].first['_links']['self']
  # => "https://api.beta.tab.com.au/v1/historical-results-service/VIC/racing/2026-12-02/M/R/races/1"
  race = tab_client.follow(race_url)
```
Or by its parts:
```ruby
  race = tab_client.historical_results_service_racing_races(jurisdiction: 'VIC', date: '2026-12-02', venue_mnemonic: 'M', race_type: 'R', race_number: 1)
  race['runners'].first
  # => {"runnerName" => "ABYDOS", "runnerNumber" => 1, "finishingPosition" => 4, "barrierNumber" => 7, "trainerName" => ..., "riderDriverName" => ...,
  #     "fixedOdds" => {"returnWin" => 5, "returnWinOpen" => 6, "returnPlace" => 1.45, "winDeduction" => 0, "placeDeduction" => 0, "bettingStatus" => "Loser", ...},
  #     "parimutuel" => {"returnWin" => 5.6, "returnPlace" => 1.6, "bettingStatus" => "Normal"}}
```
A race also has its `results`, `scratchings`, `pools` and `dividends`. `follow` takes only a URL under TAB's API.

Each method returns the JSON as TAB gives it, parsed.

### Errors

A date TAB has no results for raises `TAB::NotFoundError`. Any other error TAB gives, and a page which isn't JSON, raise `TAB::APIError`. Both are `TAB::Error`s, with the `code`, `message` and `body`.

Where a required argument is missing, the method raises an `ArgumentError` naming each one, before starting the browser.

### The browser

TAB's API answers a browser, and not other clients. So the client gets each URL in Chrome, and reads the JSON off the page. TAB answers only from Australia; elsewhere, a request is refused or goes unanswered.

Chrome runs headless, sending the user agent a Chrome window gives, `TAB::Client::USER_AGENT`, since TAB refuses headless Chrome's own. A window sends Chrome's own. Either can be told otherwise:
```ruby
  TAB::Client.new(headless: false, user_agent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/159.0.0.0 Safari/537.36')
```

The client starts Chrome at its first request, and `shutdown` quits it. Or it's given a browser, which it leaves running, such as a logged-in account's:
```ruby
  TAB::Client.new(driver: driver)
```

### Pacing

The client waits a second between the end of one request and the start of the next. The interval, in seconds, is `request_interval:`:
```ruby
  TAB::Client.new(request_interval: 2)
```

### Logging

Given a logger, the client logs each URL it gets, and any error TAB gives:
```ruby
  TAB::Client.new(logger: Logger.new($stdout))
```

## Tests

`rake test` runs the tests, with a stand-in for the browser. `rake test:live` asks TAB itself, so it starts Chrome and wants an Australian connection.

## Contributing

1. Fork it: https://github.com/thoran/tab/fork
2. Create your feature branch: `git checkout -b my-new-feature`
3. Commit your changes: `git commit -am 'Add some feature'`
4. Push to the branch: `git push origin my-new-feature`
5. Create a new pull request
