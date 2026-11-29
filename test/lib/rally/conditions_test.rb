require "test_helper"
require "net/http"

# Rally::Conditions against the local weather stub over real HTTP. RALLY_NOW
# and WEATHER_URL (ok) come from test_helper; every test starts with a cold cache.
class Rally::ConditionsTest < ActiveSupport::TestCase
  NOW = Time.iso8601(RALLY_COMP_NOW)

  def hits(scenario = :ok)
    JSON.parse(Net::HTTP.get(URI("#{WeatherStub.url(scenario)}/__hits")))
  end

  def total(counts)
    counts["points"].values.sum + counts["hourly"].values.sum
  end

  def court(id)
    Rally::Courts.all.find { |c| c.id == id }
  end

  def key_for(city_key, court_id, url: WeatherStub.url, clock: RALLY_COMP_NOW)
    c = court(court_id)
    Rally::Conditions.cache_key(url, city_key, c.lat, c.lon, clock)
  end

  # Replaces a singleton method for the block, then restores the original.
  def override(object, name, impl)
    singleton = object.singleton_class
    original = singleton.instance_method(name) if singleton.method_defined?(name, false)
    singleton.send(:define_method, name, &impl)
    yield
  ensure
    original ? singleton.send(:define_method, name, original) : singleton.send(:remove_method, name)
  end

  test "three entries in CO, CA, NJ order with the comp 04 values" do
    entries = Rally::Conditions.call(NOW)

    assert entries.all? { |entry| entry.is_a?(Rally::ConditionsEntry) }
    assert_equal [
      [ "Highlands Ranch", "CO", true, "northridge-park", "2026-11-17T18:00:00-07:00", 41, 14, 10, "breezy",
        "2026-11-17T17:40:00-07:00", "America/Denver", "2026-11-17T17:40:00-07:00" ],
      [ "Santa Monica", "CA", true, "ocean-park", "2026-11-17T17:00:00-08:00", 66, 8, 0, "playable",
        "2026-11-17T16:40:00-08:00", "America/Los_Angeles", "2026-11-17T16:40:00-08:00" ],
      [ "Hoboken", "NJ", true, "pier-a-park", "2026-11-17T20:30:00-05:00", 47, 9, 70, "not_today",
        "2026-11-17T19:40:00-05:00", "America/New_York", "2026-11-17T19:40:00-05:00" ]
    ], entries.map { |e|
      [ e.city, e.state, e.available, e.next_open[:court_id], e.next_open[:time], e.temp_f, e.wind_mph, e.rain_pct,
        e.verdict, e.updated_at, e.time_zone, e.checked_at ]
    }
    assert_equal "Northridge Park", entries.first.next_open[:court_name]
  end

  test "next_open nil returns unavailable entries without any fetch" do
    before = total(hits)

    entries = override(Rally::Schedule, :next_open_for_city, ->(_courts, _instant) { nil }) { Rally::Conditions.call(NOW) }

    assert_equal before, total(hits)
    entries.each do |entry|
      refute entry.available
      assert_nil entry.next_open
      assert_equal [ nil, nil, nil, nil, nil ], [ entry.temp_f, entry.wind_mph, entry.rain_pct, entry.verdict, entry.updated_at ]
      refute_nil entry.checked_at
    end
  end

  test "a slot outside the forecast periods is unavailable, keeps next_open, and the valid forecast is still cached" do
    later = "2026-11-24T12:00:00-07:00" # next open slots fall after the stub's last period
    ENV["RALLY_NOW"] = later

    entries = Rally::Conditions.call(Time.iso8601(later))

    entries.each do |entry|
      refute entry.available, entry.city
      refute_nil entry.next_open
      assert_nil entry.temp_f
      assert_nil entry.updated_at
    end
    assert_equal({ court_id: "redstone-park", court_name: "Redstone Park", time: "2026-11-24T15:00:00-07:00" }, entries.first.next_open)
    cached = Rails.cache.read(key_for("highlands-ranch", "redstone-park", clock: later))
    assert_equal 192, cached[:periods].size
  end

  test "the period is chosen with start <= slot start < end" do
    forecast = { periods: [
      { start: Time.utc(2026, 11, 18, 0), end: Time.utc(2026, 11, 18, 1), temp_f: 1, wind_mph: 1, rain_pct: 1 },
      { start: Time.utc(2026, 11, 18, 1), end: Time.utc(2026, 11, 18, 2), temp_f: 55, wind_mph: 5, rain_pct: 5 }
    ].freeze, fetched_at: NOW.iso8601 }
    Rails.cache.write(key_for("highlands-ranch", "northridge-park"), forecast) # Northridge 18:00 MT = 01:00 UTC

    entry = Rally::Conditions.call(NOW).first

    assert_equal [ 55, 5, 5, "playable" ], [ entry.temp_f, entry.wind_mph, entry.rain_pct, entry.verdict ]
  end

  test "a fresh cache hit is reused without a request" do
    Rally::Conditions.call(NOW)
    before = hits

    Rally::Conditions.call(NOW)

    assert_equal before["points"], hits["points"]
    assert_equal before["hourly"], hits["hourly"]
  end

  test "a cache entry older than 10 minutes or from the future is a miss" do
    key = key_for("highlands-ranch", "northridge-park")
    [ (NOW - 11.minutes).iso8601, (NOW + 1.minute).iso8601 ].each do |fetched_at|
      Rails.cache.write(key, { periods: [].freeze, fetched_at: fetched_at })
      before = hits["points"]["CO"]

      entry = Rally::Conditions.call(NOW).first

      assert_equal before + 1, hits["points"]["CO"], fetched_at
      assert entry.available
      assert_equal "2026-11-17T17:40:00-07:00", entry.updated_at
    end
  end

  test "a forecast fetched by this call is used even when fetched_at is later than the instant" do
    instant = NOW - 5.minutes # the clock (RALLY_NOW) reads NOW when the fetch lands

    entry = Rally::Conditions.call(instant).first

    assert entry.available
    assert_equal "2026-11-17T17:35:00-07:00", entry.checked_at
    assert_equal "2026-11-17T17:40:00-07:00", entry.updated_at
  end

  test "cache keys are separate per weather URL and per clock" do
    Rally::Conditions.call(NOW)
    ENV["WEATHER_URL"] = WeatherStub.url(:weather_fail_all)

    assert Rally::Conditions.call(NOW).none?(&:available)

    ENV["WEATHER_URL"] = WeatherStub.url(:ok)
    ENV["RALLY_NOW"] = "2026-11-18T00:40:00Z" # the same instant, a different RALLY_NOW string
    before = hits["points"]["CO"]
    Rally::Conditions.call(NOW)

    assert_equal before + 1, hits["points"]["CO"]
  end

  test "only successes are cached" do
    ENV["WEATHER_URL"] = WeatherStub.url(:weather_fail_one)

    entries = Rally::Conditions.call(NOW)

    assert_equal [ true, true, false ], entries.map(&:available)
    url = WeatherStub.url(:weather_fail_one)
    assert Rails.cache.read(key_for("highlands-ranch", "northridge-park", url: url))
    assert Rails.cache.read(key_for("santa-monica", "ocean-park", url: url))
    assert_nil Rails.cache.read(key_for("hoboken", "pier-a-park", url: url))
  end

  test "cache reads and writes happen on the calling thread only" do
    threads = Queue.new
    spy = Module.new do
      define_method(:read) { |*args, **opts| threads << Thread.current; super(*args, **opts) }
      define_method(:write) { |*args, **opts| threads << Thread.current; super(*args, **opts) }
    end
    Rails.cache.singleton_class.prepend(spy)

    Rally::Conditions.call(NOW)

    seen = []
    seen << threads.pop until threads.empty?
    assert_equal 6, seen.size # three reads, three writes
    assert seen.all? { |thread| thread == Thread.current }
  ensure
    spy&.instance_methods(false)&.each { |name| spy.send(:remove_method, name) }
  end

  test "misses are fetched in parallel: three 2 s cities finish in about 2 s" do
    ENV["WEATHER_URL"] = WeatherStub.url(:weather_slow)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    entries = Rally::Conditions.call(NOW)

    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 3.5
    assert_equal [ "breezy", "playable", "not_today" ], entries.map(&:verdict)
  end

  test "a weather failure never raises" do
    override(Rally::Weather, :fetch_forecast, ->(*) { raise Rally::Weather::Error, "boom" }) do
      entries = Rally::Conditions.call(NOW)

      assert entries.none?(&:available)
      assert entries.all?(&:next_open)
    end
  end
end
