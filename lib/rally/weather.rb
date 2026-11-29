require "json"
require "net/http"
require "timeout"
require "time"
require "uri"

module Rally
  # The National Weather Service client. It is the only outbound HTTP in the
  # app: WEATHER_URL is the only host it calls, and it sends no key.
  #
  # fetch_forecast is safe to run on a worker thread: it does HTTP and parsing
  # only, and never touches Rails.cache.
  module Weather
    DEFAULT_URL = "https://api.weather.gov".freeze
    USER_AGENT = "Rally test app (hello@example.com)".freeze
    ACCEPT = "application/geo+json".freeze
    BUDGET_SECONDS = 3.0
    FRESH_FOR = 10.minutes
    MAX_BODY_BYTES = 4 * 1024 * 1024

    # Any failure to get a usable forecast: an HTTP error, a malformed body,
    # an off-origin forecastHourly URL or the deadline passing.
    class Error < StandardError; end
    class DeadlineExceeded < Error; end

    class << self
      # ENV["WEATHER_URL"], read on every call, default https://api.weather.gov.
      def weather_url
        value = ENV["WEATHER_URL"].to_s.strip
        value.empty? ? DEFAULT_URL : value
      end

      # A monotonic deadline budget seconds from now (elapsed time, never a
      # wall-clock read).
      def deadline(budget = BUDGET_SECONDS)
        monotonic + budget
      end

      # GET {weather_url}/points/{lat},{lon}, then its properties.forecastHourly
      # (only when that URL has weather_url's scheme, host and port). One
      # monotonic deadline covers both calls, including the body reads.
      # Returns [{ start:, end:, temp_f:, wind_mph:, rain_pct: }] (start/end as
      # UTC Times). Raises Weather::Error on any failure.
      def fetch_forecast(lat, lon, weather_url, deadline)
        base = parse_base(weather_url)
        points_uri = URI.parse("#{weather_url.to_s.chomp('/')}/points/#{lat.round(4)},#{lon.round(4)}")
        points = get_json(points_uri, deadline)

        hourly_url = points.is_a?(Hash) ? points.dig("properties", "forecastHourly") : nil
        raise Error, "points response has no properties.forecastHourly" unless hourly_url.is_a?(String) && !hourly_url.empty?

        hourly_uri = parse_uri(hourly_url)
        raise Error, "forecastHourly is not on #{weather_url}" unless same_origin?(base, hourly_uri)

        normalize(get_json(hourly_uri, deadline))
      end

      # True when fetched_at (an ISO 8601 string) is no later than instant and
      # no more than 10 minutes before it. Used for cache hits only.
      def fresh?(fetched_at, instant)
        fetched = Time.iso8601(fetched_at.to_s)
        fetched <= instant && (instant - fetched) <= FRESH_FOR
      rescue ArgumentError
        false
      end

      # Validates an hourly forecast document and normalizes its periods. Every
      # period must be valid before any of it counts as a success.
      def normalize(document)
        periods = document.is_a?(Hash) ? document.dig("properties", "periods") : nil
        raise Error, "forecast has no periods" unless periods.is_a?(Array) && periods.any?

        periods.each_with_index.map { |period, index| normalize_period(period, index) }.freeze
      end

      private
        def monotonic
          Process.clock_gettime(Process::CLOCK_MONOTONIC)
        end

        def remaining(deadline)
          left = deadline - monotonic
          raise DeadlineExceeded, "weather deadline passed" if left <= 0

          left
        end

        def parse_base(weather_url)
          uri = parse_uri(weather_url.to_s)
          raise Error, "WEATHER_URL must be an http(s) URL" unless uri.host

          uri
        end

        def parse_uri(text)
          uri = URI.parse(text)
          raise Error, "not an http(s) URL: #{text}" unless uri.is_a?(URI::HTTP) && uri.host

          uri
        rescue URI::InvalidURIError
          raise Error, "not a valid URL: #{text}"
        end

        def same_origin?(base, other)
          base.scheme == other.scheme && base.host.casecmp?(other.host) && base.port == other.port
        end

        # One GET under the shared deadline. No proxy, no retries, no redirects;
        # every timeout is the time left, and a Timeout guard stops a blocked or
        # trickling read at the deadline. The connection is always closed.
        def get_json(uri, deadline)
          left = remaining(deadline)
          http = Net::HTTP.new(uri.host, uri.port, nil)
          http.use_ssl = uri.scheme == "https"
          http.open_timeout = left
          http.read_timeout = left
          http.write_timeout = left
          http.max_retries = 0

          body = nil
          Timeout.timeout(left, DeadlineExceeded, "weather deadline passed") do
            http.start do |connection|
              connection.request(build_request(uri)) do |response|
                unless response.is_a?(Net::HTTPSuccess)
                  raise Error, "GET #{uri.path} returned HTTP #{response.code}"
                end

                body = read_body(response, deadline)
              end
            end
          end
          remaining(deadline)

          JSON.parse(body.to_s)
        rescue JSON::ParserError
          raise Error, "GET #{uri.path} returned malformed JSON"
        rescue Error
          raise
        rescue StandardError => e
          raise Error, "GET #{uri.path} failed: #{e.class}"
        ensure
          http.finish if http&.started?
        end

        def build_request(uri)
          request = Net::HTTP::Get.new(uri)
          request["User-Agent"] = USER_AGENT
          request["Accept"] = ACCEPT
          request
        end

        def read_body(response, deadline)
          buffer = +""
          response.read_body do |chunk|
            remaining(deadline)
            buffer << chunk
            raise Error, "response body too large" if buffer.bytesize > MAX_BODY_BYTES
          end
          buffer
        end

        def normalize_period(period, index)
          raise Error, "periods[#{index}] is not an object" unless period.is_a?(Hash)

          start = parse_time(period["startTime"], index, "startTime")
          finish = parse_time(period["endTime"], index, "endTime")
          raise Error, "periods[#{index}] ends before it starts" unless finish > start

          raise Error, "periods[#{index}].temperatureUnit is not F" unless period["temperatureUnit"] == "F"

          temp = period["temperature"]
          raise Error, "periods[#{index}].temperature is not a number" unless temp.is_a?(Numeric) && temp.to_f.finite?

          {
            start: start,
            end: finish,
            temp_f: temp,
            wind_mph: wind_mph(period["windSpeed"], index),
            rain_pct: rain_pct(period, index)
          }.freeze
        end

        def parse_time(value, index, field)
          raise Error, "periods[#{index}].#{field} is missing" unless value.is_a?(String)

          Time.iso8601(value).utc
        rescue ArgumentError
          raise Error, "periods[#{index}].#{field} is not an ISO 8601 time"
        end

        # The largest integer in windSpeed: "10 to 15 mph" gives 15.
        def wind_mph(value, index)
          speeds = value.is_a?(String) ? value.scan(/\d+/).map(&:to_i) : []
          raise Error, "periods[#{index}].windSpeed has no speed" if speeds.empty?

          speeds.max
        end

        # probabilityOfPrecipitation.value; null counts as 0.
        def rain_pct(period, index)
          pop = period["probabilityOfPrecipitation"]
          raise Error, "periods[#{index}].probabilityOfPrecipitation is missing" unless pop.is_a?(Hash) && pop.key?("value")

          value = pop["value"]
          return 0 if value.nil?

          unless value.is_a?(Numeric) && value.to_f.finite? && value >= 0 && value <= 100
            raise Error, "periods[#{index}].probabilityOfPrecipitation.value is not a percentage"
          end

          value
        end
    end
  end
end
