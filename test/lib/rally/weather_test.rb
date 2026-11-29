require "test_helper"

class Rally::WeatherTest < ActiveSupport::TestCase
  NOW = Time.iso8601("2026-11-17T17:40:00-07:00")

  # A throwaway local HTTP server for one test, with a recording rack app.
  class LocalServer
    attr_reader :url, :requests

    def initialize(&handler)
      @requests = Queue.new
      @handler = handler
      app = lambda do |env|
        @requests << { path: env["PATH_INFO"], user_agent: env["HTTP_USER_AGENT"], accept: env["HTTP_ACCEPT"] }
        @handler.call(env, self)
      end
      @server = Puma::Server.new(app, nil, min_threads: 0, max_threads: 8, log_writer: Puma::LogWriter.null)
      port = @server.add_tcp_listener("127.0.0.1", 0).addr[1]
      @url = "http://127.0.0.1:#{port}"
      @server.run
    end

    def paths
      list = []
      list << @requests.pop until @requests.empty?
      list
    end

    def stop
      @server.stop(true)
    end
  end

  # A rack body that yields its chunks slowly.
  class TrickleBody
    def initialize(chunks, pause)
      @chunks = chunks
      @pause = pause
    end

    def each
      @chunks.each do |chunk|
        yield chunk
        sleep @pause
      end
    end
  end

  def period(start: "2026-11-17T18:00:00-07:00", finish: "2026-11-17T19:00:00-07:00", temperature: 41, unit: "F",
             wind: "14 mph", rain: { "value" => 10 })
    p = { "startTime" => start, "endTime" => finish, "temperature" => temperature, "temperatureUnit" => unit, "windSpeed" => wind }
    p["probabilityOfPrecipitation"] = rain unless rain == :absent
    p
  end

  def forecast(*periods)
    { "properties" => { "periods" => periods } }
  end

  def serve(&handler)
    server = LocalServer.new(&handler)
    @servers << server
    server
  end

  def json(body, status = 200)
    [ status, { "content-type" => "application/geo+json" }, [ JSON.generate(body) ] ]
  end

  def elapsed
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
  ensure
    @elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  end

  setup { @servers = [] }
  teardown { @servers.each(&:stop) }

  test "weather_url reads WEATHER_URL on every call, default api.weather.gov" do
    ENV["WEATHER_URL"] = "http://127.0.0.1:1"
    assert_equal "http://127.0.0.1:1", Rally::Weather.weather_url

    ENV.delete("WEATHER_URL")
    assert_equal "https://api.weather.gov", Rally::Weather.weather_url
  end

  test "fetches points then forecastHourly with the User-Agent, Accept and rounded coordinates" do
    server = serve do |env, s|
      if env["PATH_INFO"].start_with?("/points/")
        json("properties" => { "forecastHourly" => "#{s.url}/gridpoints/CO/hourly" })
      else
        json(forecast(period))
      end
    end

    periods = Rally::Weather.fetch_forecast(39.123456, -104.987654, server.url, Rally::Weather.deadline)
    requests = server.paths

    assert_equal [ "/points/39.1235,-104.9877", "/gridpoints/CO/hourly" ], requests.map { |r| r[:path] }
    requests.each do |request|
      assert_equal "Rally test app (hello@example.com)", request[:user_agent]
      assert_equal "application/geo+json", request[:accept]
    end
    assert_equal [ { start: Time.utc(2026, 11, 18, 1), end: Time.utc(2026, 11, 18, 2), temp_f: 41, wind_mph: 14, rain_pct: 10 } ], periods
  end

  test "a forecastHourly on another host or port is refused and never contacted" do
    other = serve { |_env, _s| json(forecast(period)) }
    server = serve { |_env, _s| json("properties" => { "forecastHourly" => "#{other.url}/gridpoints/CO/hourly" }) }

    error = assert_raises(Rally::Weather::Error) { Rally::Weather.fetch_forecast(39.5, -104.9, server.url, Rally::Weather.deadline) }
    assert_match(/not on/, error.message)
    assert_empty other.paths

    https = serve { |_env, s| json("properties" => { "forecastHourly" => s.url.sub("http:", "https:") + "/x" }) }
    assert_raises(Rally::Weather::Error) { Rally::Weather.fetch_forecast(39.5, -104.9, https.url, Rally::Weather.deadline) }
  end

  test "a non-2xx status raises without a retry" do
    server = serve { |_env, _s| json({ "error" => "boom" }, 500) }

    assert_raises(Rally::Weather::Error) { Rally::Weather.fetch_forecast(39.5, -104.9, server.url, Rally::Weather.deadline) }
    assert_equal 1, server.paths.size
  end

  test "a malformed body raises" do
    server = serve { |_env, _s| [ 200, {}, [ "{not json" ] ] }
    assert_raises(Rally::Weather::Error) { Rally::Weather.fetch_forecast(39.5, -104.9, server.url, Rally::Weather.deadline) }

    missing = serve { |_env, _s| json("properties" => {}) }
    assert_raises(Rally::Weather::Error) { Rally::Weather.fetch_forecast(39.5, -104.9, missing.url, Rally::Weather.deadline) }
  end

  test "a blocked response fails at the shared deadline" do
    server = serve do |_env, _s|
      sleep 3
      json({})
    end

    elapsed do
      assert_raises(Rally::Weather::Error) { Rally::Weather.fetch_forecast(39.5, -104.9, server.url, Rally::Weather.deadline(0.5)) }
    end
    assert_operator @elapsed, :<, 1.5
  end

  test "a trickling body cannot extend the deadline past its budget" do
    server = serve do |_env, _s|
      [ 200, { "content-type" => "application/json" }, TrickleBody.new(Array.new(20, " "), 0.2) ]
    end

    elapsed do
      assert_raises(Rally::Weather::Error) { Rally::Weather.fetch_forecast(39.5, -104.9, server.url, Rally::Weather.deadline(0.6)) }
    end
    assert_operator @elapsed, :<, 1.5
  end

  test "one deadline covers both calls" do
    server = serve do |env, s|
      if env["PATH_INFO"].start_with?("/points/")
        sleep 0.4
        json("properties" => { "forecastHourly" => "#{s.url}/hourly" })
      else
        sleep 0.4
        json(forecast(period))
      end
    end

    assert_raises(Rally::Weather::Error) { Rally::Weather.fetch_forecast(39.5, -104.9, server.url, Rally::Weather.deadline(0.6)) }
    assert Rally::Weather.fetch_forecast(39.5, -104.9, server.url, Rally::Weather.deadline(2.0)).any?
  end

  test "an expired deadline raises before any request" do
    server = serve { |_env, _s| json({}) }

    assert_raises(Rally::Weather::Error) { Rally::Weather.fetch_forecast(39.5, -104.9, server.url, Rally::Weather.deadline(-1)) }
    assert_empty server.paths
  end

  test "wind is the largest integer in windSpeed" do
    assert_equal 15, Rally::Weather.normalize(forecast(period(wind: "10 to 15 mph"))).first[:wind_mph]
    assert_equal 8, Rally::Weather.normalize(forecast(period(wind: "8 mph"))).first[:wind_mph]
  end

  test "a null probabilityOfPrecipitation.value counts as 0" do
    assert_equal 0, Rally::Weather.normalize(forecast(period(rain: { "value" => nil }))).first[:rain_pct]
  end

  test "normalize rejects empty, inverted and invalid periods" do
    [
      { "properties" => { "periods" => [] } },
      { "properties" => {} },
      "periods",
      forecast(period(finish: "2026-11-17T18:00:00-07:00")),
      forecast(period(start: "yesterday")),
      forecast(period(unit: "C")),
      forecast(period(temperature: nil)),
      forecast(period(temperature: "41")),
      forecast(period(wind: "calm")),
      forecast(period(wind: nil)),
      forecast(period(rain: { "value" => 150 })),
      forecast(period(rain: { "value" => "10" })),
      forecast(period(rain: :absent)),
      forecast(period, "not a period")
    ].each do |document|
      assert_raises(Rally::Weather::Error, document.inspect) { Rally::Weather.normalize(document) }
    end
  end

  test "fresh? is true up to 10 minutes old and false when older or in the future" do
    assert Rally::Weather.fresh?(NOW.iso8601, NOW)
    assert Rally::Weather.fresh?((NOW - 10.minutes).iso8601, NOW)
    refute Rally::Weather.fresh?((NOW - 10.minutes - 1).iso8601, NOW)
    refute Rally::Weather.fresh?((NOW + 1).iso8601, NOW)
    refute Rally::Weather.fresh?("not a time", NOW)
    refute Rally::Weather.fresh?(nil, NOW)
  end
end
