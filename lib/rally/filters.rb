module Rally
  # The finder's filters, parsed from the page or API query string
  # (?state=&day=&time=&lights=1&parking=1).
  Filters = Data.define(:state, :day, :time, :lights, :parking)

  class Filters
    STATES = %w[all CO CA NJ].freeze
    DAYS = %w[today tomorrow sat].freeze
    TIMES = %w[any am pm eve].freeze
    DEFAULTS = { state: "all", day: "today", time: "any", lights: false, parking: false }.freeze

    NOON = 12 * 60
    EVENING = 17 * 60

    class << self
      # Accepts ActionController::Parameters or a Hash (string or symbol keys).
      # An array value uses its first element. Unknown or invalid values fall
      # back to all/today/any/false/false; lights and parking are true only for
      # the exact value "1". It never raises.
      def parse(params)
        new(
          state: choice(params, :state, STATES),
          day: choice(params, :day, DAYS),
          time: choice(params, :time, TIMES),
          lights: value(params, :lights) == "1",
          parking: value(params, :parking) == "1"
        )
      rescue StandardError
        default
      end

      def default
        new(**DEFAULTS)
      end

      # am is before 12:00, pm is 12:00-16:59, eve is 17:00 or later, any is
      # every slot. hhmm is a local "HH:MM".
      def in_time_bucket?(hhmm, time)
        hour, minute = Zoned.parse_hhmm(hhmm)
        minutes = (hour * 60) + minute

        case time.to_s
        when "am" then minutes < NOON
        when "pm" then minutes >= NOON && minutes < EVENING
        when "eve" then minutes >= EVENING
        else true
        end
      end

      private
        def choice(params, key, allowed)
          raw = value(params, key)
          allowed.include?(raw) ? raw : DEFAULTS.fetch(key)
        end

        # The raw string for key, or nil. Reads only the named key, so an
        # unpermitted ActionController::Parameters is never converted to a Hash.
        def value(params, key)
          return nil if params.nil?

          raw = params[key.to_s]
          raw = params[key] if raw.nil? && params.is_a?(Hash)
          raw = raw.first if raw.is_a?(Array)
          raw.is_a?(String) ? raw : nil
        end
    end
  end
end
