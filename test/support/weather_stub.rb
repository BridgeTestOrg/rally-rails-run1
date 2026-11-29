require "json"
require "puma"
require "puma/server"
require "puma/log_writer"

# A dependency-free local stand-in for the National Weather Service, on
# in-process Puma servers bound to 127.0.0.1 on free ports. Each scenario gets
# its own server, booted once per test process (parallel workers each get their
# own). The scenario is fixed when its server boots: there is no control
# endpoint and no reset hook, so tests compare /__hits counts before and after.
#
# Routes:
# - GET /healthz: 200.
# - GET /points/{lat},{lon}: maps to a city by the nearest court and returns
#   properties.forecastHourly = <base>/gridpoints/{CITY}/hourly.
# - GET /gridpoints/{CITY}/hourly: 192 one-hour periods from 2026-11-16T00:00
#   local to 2026-11-24T00:00 local, at the city's standard offset, with the
#   scenario's constant values.
# - GET /__hits: { points: {CO, CA, NJ}, hourly: {CO, CA, NJ},
#   userAgent: {CO, CA, NJ} } (counted on arrival; the last User-Agent seen).
# Anything else is a JSON 404.
#
# Scenarios:
# - ok (comp 04): CO 41 F / "14 mph" / 10 %, CA 66 / "8 mph" / 0, NJ 47 / "9 mph" / 70.
# - weather_fail_one (comp 06): NJ /points answers HTTP 500; CO and CA as ok.
# - weather_fail_all (comp 07): every /points answers HTTP 500.
# - weather_slow: /points answers at once; each forecastHourly waits 2 s, then
#   answers with the ok values (about 2 s per city, inside the 3 s budget).
# - weather_timeout: every request, /points included, waits 4 s (past the 3 s
#   budget), so every city is unavailable.
module WeatherStub
  JSON_HEADERS = { "content-type" => "application/json" }.freeze
  GEO_JSON_HEADERS = { "content-type" => "application/geo+json" }.freeze

  SCENARIOS = %i[ok weather_fail_one weather_fail_all weather_slow weather_timeout].freeze
  CITIES = %w[CO CA NJ].freeze

  # Each city's standard offset (DST ended on 1 Nov 2026) and its constant ok values.
  CITY_FORECASTS = {
    "CO" => { offset: "-07:00", temperature: 41, wind: "14 mph", rain: 10 },
    "CA" => { offset: "-08:00", temperature: 66, wind: "8 mph", rain: 0 },
    "NJ" => { offset: "-05:00", temperature: 47, wind: "9 mph", rain: 70 }
  }.freeze

  PERIOD_COUNT = 192
  FIRST_LOCAL_HOUR = Time.utc(2026, 11, 16, 0, 0, 0)
  SLOW_HOURLY_SECONDS = 2
  TIMEOUT_SECONDS = 4

  # Per-server request recorder, safe under Puma's concurrent threads.
  class Hits
    def initialize
      @lock = Monitor.new
      @points = CITIES.to_h { |city| [ city, 0 ] }
      @hourly = CITIES.to_h { |city| [ city, 0 ] }
      @user_agent = CITIES.to_h { |city| [ city, nil ] }
    end

    def record(kind, city, user_agent)
      @lock.synchronize do
        (kind == :points ? @points : @hourly)[city] += 1
        @user_agent[city] = user_agent
      end
    end

    def to_h
      @lock.synchronize { { points: @points.dup, hourly: @hourly.dup, userAgent: @user_agent.dup } }
    end
  end

  class App
    POINTS = %r{\A/points/(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)\z}
    HOURLY = %r{\A/gridpoints/([A-Z]{2})/hourly\z}

    attr_writer :base_url

    def initialize(scenario)
      @scenario = scenario
      @hits = Hits.new
    end

    def call(env)
      WeatherStub.record_request
      return not_found(env) unless env["REQUEST_METHOD"] == "GET"

      path = env["PATH_INFO"]
      user_agent = env["HTTP_USER_AGENT"]

      if path == "/healthz"
        json(200, status: "ok")
      elsif path == "/__hits"
        json(200, @hits.to_h)
      elsif (match = POINTS.match(path))
        points(WeatherStub.city_for(match[1].to_f, match[2].to_f), user_agent)
      elsif (match = HOURLY.match(path)) && CITIES.include?(match[1])
        hourly(match[1], user_agent)
      else
        not_found(env)
      end
    end

    private
      def points(city, user_agent)
        @hits.record(:points, city, user_agent)
        sleep(TIMEOUT_SECONDS) if @scenario == :weather_timeout

        if @scenario == :weather_fail_all || (@scenario == :weather_fail_one && city == "NJ")
          return json(500, error: "stub failure", city: city)
        end

        [ 200, GEO_JSON_HEADERS.dup, [ JSON.generate(properties: { forecastHourly: "#{@base_url}/gridpoints/#{city}/hourly" }) ] ]
      end

      def hourly(city, user_agent)
        @hits.record(:hourly, city, user_agent)
        sleep(TIMEOUT_SECONDS) if @scenario == :weather_timeout
        sleep(SLOW_HOURLY_SECONDS) if @scenario == :weather_slow

        [ 200, GEO_JSON_HEADERS.dup, [ JSON.generate(WeatherStub.forecast(city)) ] ]
      end

      def json(status, body)
        [ status, JSON_HEADERS.dup, [ JSON.generate(body) ] ]
      end

      def not_found(env)
        json(404, error: "not_found", path: env["PATH_INFO"])
      end
  end

  @lock = Monitor.new
  @request_count = 0
  @servers = {}

  class << self
    # Base URL of the scenario's running stub, e.g. "http://127.0.0.1:54321".
    def url(scenario = :ok)
      scenario = scenario.to_sym
      raise ArgumentError, "unknown weather scenario: #{scenario.inspect}" unless SCENARIOS.include?(scenario)

      boot(scenario)
    end

    # Requests received by every stub server in this process.
    def request_count
      @lock.synchronize { @request_count }
    end

    def record_request
      @lock.synchronize { @request_count += 1 }
    end

    # The stub city (CO, CA or NJ) whose court is nearest to lat, lon.
    def city_for(lat, lon)
      court = Rally::Courts.all.min_by { |c| ((c.lat - lat)**2) + ((c.lon - lon)**2) }
      court.state
    end

    # The NWS-shaped hourly forecast document for a city.
    def forecast(city)
      values = CITY_FORECASTS.fetch(city)
      periods = (0...PERIOD_COUNT).map do |index|
        start = FIRST_LOCAL_HOUR + (index * 3600)
        {
          number: index + 1,
          startTime: local_iso(start, values[:offset]),
          endTime: local_iso(start + 3600, values[:offset]),
          isDaytime: (6...18).cover?(start.hour),
          temperature: values[:temperature],
          temperatureUnit: "F",
          probabilityOfPrecipitation: { unitCode: "wmoUnit:percent", value: values[:rain] },
          windSpeed: values[:wind],
          windDirection: "W",
          shortForecast: "Stub"
        }
      end

      { type: "Feature", properties: { units: "us", periods: periods } }
    end

    private
      # A wall time (held as a UTC Time) written with the city's offset.
      def local_iso(wall, offset)
        wall.strftime("%Y-%m-%dT%H:%M:%S") + offset
      end

      def boot(scenario)
        @lock.synchronize do
          @servers = {} unless @pid == Process.pid
          @pid = Process.pid
          return @servers[scenario] if @servers.key?(scenario)

          app = App.new(scenario)
          server = Puma::Server.new(app, nil, min_threads: 0, max_threads: 16, log_writer: Puma::LogWriter.null)
          port = server.add_tcp_listener("127.0.0.1", 0).addr[1]
          url = "http://127.0.0.1:#{port}"
          app.base_url = url
          server.run
          @servers[scenario] = url
        end
      end
  end
end
