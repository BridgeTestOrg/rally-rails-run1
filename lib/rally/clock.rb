require "time"

module Rally
  # The app's single clock.
  #
  # This is the only clock read in the app: Time.now, Time.current,
  # Time.zone.now, Date.today and DateTime.now must not appear anywhere else in
  # app/ or lib/. Every time-dependent path calls Rally::Clock.now so RALLY_NOW
  # can replace the clock everywhere.
  module Clock
    OFFSET = /(?:Z|[+-]\d{2}:\d{2})\z/

    class << self
      # The RALLY_NOW instant (as a UTC Time) when set, otherwise the system
      # time. RALLY_NOW is read on every call so tests can change it.
      def now
        value = ENV["RALLY_NOW"]
        return Time.now if value.nil?

        parse(value)
      end

      private
        def parse(value)
          text = value.strip
          unless text.match?(OFFSET)
            raise ArgumentError, "RALLY_NOW must be an ISO 8601 time with an explicit offset (Z or ±HH:MM), got #{value.inspect}"
          end

          Time.iso8601(text).utc
        rescue ArgumentError => e
          raise e if e.message.start_with?("RALLY_NOW")

          raise ArgumentError, "RALLY_NOW is not a valid ISO 8601 time: #{value.inspect}"
        end
    end
  end
end
