module Rally
  # One city's live conditions.
  #
  # next_open: { court_id:, court_name:, time: "ISO with offset" } or nil.
  # checked_at: the request's schedule snapshot (the instant passed to
  #   Conditions.call), formatted in the city's zone.
  # updated_at: when the forecast was fetched, formatted in the city's zone, or
  #   nil when unavailable. On a live clock a fresh fetch can make it slightly
  #   later than checked_at.
  ConditionsEntry = Data.define(:city, :state, :available, :next_open, :temp_f, :wind_mph,
                                :rain_pct, :verdict, :updated_at, :time_zone, :checked_at)

  # Live conditions for the three launch cities, for each city's next open slot.
  #
  # Cache reads and writes happen on the calling thread only; each miss is
  # fetched on its own thread, all at once, under its own 3 s budget. Only
  # successes are cached (Rails.cache, 10 minutes). A weather failure never
  # escapes call: that city is just unavailable. Cache-store errors are left to
  # the store's built-in failsafe handling (Solid Cache in production).
  module Conditions
    CACHE_NAMESPACE = "rally/weather/v1".freeze
    CITIES = [
      { key: "highlands-ranch", city: "Highlands Ranch", state: "CO" },
      { key: "santa-monica", city: "Santa Monica", state: "CA" },
      { key: "hoboken", city: "Hoboken", state: "NJ" }
    ].freeze

    class << self
      # [ConditionsEntry] in CO, CA, NJ order. Never raises for weather failures.
      def call(instant)
        weather_url = Weather.weather_url
        clock = clock_key
        plans = CITIES.map { |city| plan(city, instant, weather_url, clock) }

        fetched = fetch_misses(plans.select { |p| p[:next_open] && p[:forecast].nil? }, weather_url)
        fetched.each do |key, forecast|
          plan = plans.find { |p| p[:city][:key] == key }
          Rails.cache.write(plan[:cache_key], forecast, expires_in: Weather::FRESH_FOR)
          plan[:forecast] = forecast
        end

        plans.map { |p| entry(p, instant) }
      end

      # ["rally/weather/v1", weather_url, city_key, lat, lon, clock_key]
      def cache_key(weather_url, city_key, lat, lon, clock)
        [ CACHE_NAMESPACE, weather_url, city_key, lat, lon, clock ]
      end

      private
        # The RALLY_NOW string when set, otherwise "live".
        def clock_key
          value = ENV["RALLY_NOW"].to_s
          value.empty? ? "live" : value
        end

        def plan(city, instant, weather_url, clock)
          courts = Courts.all.select { |court| court.city == city[:city] }
          next_open = Schedule.next_open_for_city(courts, instant)
          plan = { city: city, time_zone: courts.first.timezone, next_open: next_open, forecast: nil }
          return plan unless next_open

          court = courts.find { |c| c.id == next_open[:court_id] }
          plan[:court] = court
          plan[:cache_key] = cache_key(weather_url, city[:key], court.lat, court.lon, clock)
          plan[:forecast] = cached(plan[:cache_key], instant)
          plan
        end

        def cached(key, instant)
          value = Rails.cache.read(key)
          return nil unless value.is_a?(Hash) && value[:periods].is_a?(Array)
          return nil unless Weather.fresh?(value[:fetched_at], instant)

          value
        end

        # { city_key => { periods:, fetched_at: } } for the misses that
        # succeeded. Every worker is started before any is waited on; results are
        # taken in completion order so each success is stamped when it lands.
        def fetch_misses(misses, weather_url)
          return {} if misses.empty?

          results = Thread::Queue.new
          workers = misses.map do |miss|
            Thread.new(miss[:city][:key], miss[:court].lat, miss[:court].lon) do |key, lat, lon|
              outcome = [ key, nil ]
              begin
                outcome = [ key, Weather.fetch_forecast(lat, lon, weather_url, Weather.deadline) ]
              rescue StandardError
                outcome = [ key, nil ]
              ensure
                results << outcome
              end
            end
          end

          successes = {}
          misses.size.times do
            key, periods = results.pop
            successes[key] = { periods: periods, fetched_at: Clock.now.iso8601 } if periods
          end
          workers.each(&:join)
          successes
        end

        def entry(plan, instant)
          tz = plan[:time_zone]
          period = covering_period(plan)
          stats = period ? weather_stats(period) : {}

          ConditionsEntry.new(
            city: plan[:city][:city],
            state: plan[:city][:state],
            available: !period.nil?,
            next_open: plan[:next_open],
            temp_f: stats[:temp_f],
            wind_mph: stats[:wind_mph],
            rain_pct: stats[:rain_pct],
            verdict: stats[:verdict],
            updated_at: period ? Zoned.iso_with_offset(Time.iso8601(plan[:forecast][:fetched_at]), tz) : nil,
            time_zone: tz,
            checked_at: Zoned.iso_with_offset(instant, tz)
          )
        end

        # The period with start <= slot start < end, or nil.
        def covering_period(plan)
          return nil unless plan[:next_open] && plan[:forecast]

          slot = Time.iso8601(plan[:next_open][:time])
          plan[:forecast][:periods].find { |period| period[:start] <= slot && slot < period[:end] }
        end

        def weather_stats(period)
          {
            temp_f: period[:temp_f],
            wind_mph: period[:wind_mph],
            rain_pct: period[:rain_pct],
            verdict: Verdict.call(temp_f: period[:temp_f], wind_mph: period[:wind_mph], rain_pct: period[:rain_pct])
          }
        end
    end
  end
end
