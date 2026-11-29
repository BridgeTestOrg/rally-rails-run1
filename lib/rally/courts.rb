require "json"
require "date"

module Rally
  # One court from data/courts.json. slots is { mon: ["HH:MM", ...], ... sun: },
  # closures is [{ date: "YYYY-MM-DD", reason: }]. Every member is frozen.
  Court = Data.define(:id, :name, :city, :state, :timezone, :lat, :lon, :courts,
                      :lights, :parking, :slots, :closures)

  # One finder row. slots: [{ hhmm:, at: "ISO with offset" }]. closed_reason is
  # the closure reason for the row's target date, or nil.
  CourtRow = Data.define(:id, :name, :city, :state, :time_zone, :courts, :lights,
                         :parking, :closed, :status_text, :closed_reason, :slots)

  # The court catalog. This module is the only reader of data/courts.json: it is
  # parsed and shape-checked once, when the module loads, and a malformed file
  # raises instead of serving partial data.
  module Courts
    PATH = Rails.root.join("data", "courts.json")

    # Rally's three launch cities, in the order the conditions API lists them.
    LAUNCH_CITIES = { "Highlands Ranch" => "CO", "Santa Monica" => "CA", "Hoboken" => "NJ" }.freeze
    COURT_COUNT = 6
    WEEKDAY_KEYS = %w[mon tue wed thu fri sat sun].freeze
    EXPECTED_HOURS = {
      "withLights" => { open: "07:00", close: "22:00" },
      "withoutLights" => { open: "07:00", close: "19:00" }
    }.freeze
    ISO_DATE = /\A\d{4}-\d{2}-\d{2}\z/

    class MalformedData < StandardError; end

    class << self
      # Every Rally::Court, in file order.
      def all
        catalog[:courts]
      end

      # { "withLights" => { open: "07:00", close: "22:00" },
      #   "withoutLights" => { open: "07:00", close: "19:00" } }
      def opening_hours
        catalog[:opening_hours]
      end

      # The finder's rows for a Rally::Filters at instant, in file order.
      # A closed court (closure on the target date, or after hours today) stays
      # as a closed row with no slots; an open court with no slot left in the
      # time bucket is dropped. count is the number of rows with closed: false.
      def query(filters, instant)
        rows = select(filters).filter_map do |court|
          status = Schedule.status(court, filters.day, instant)
          slots = status[:closed] ? [] : bucketed_slots(court, filters.day, filters.time, instant)
          next if !status[:closed] && slots.empty?

          CourtRow.new(
            id: court.id, name: court.name, city: court.city, state: court.state,
            time_zone: court.timezone, courts: court.courts, lights: court.lights,
            parking: court.parking, closed: status[:closed], status_text: status[:status_text],
            closed_reason: status[:closed_reason], slots: slots.freeze
          )
        end

        { rows: rows, count: rows.count { |row| !row.closed } }
      end

      # The /api/courts response: one entry per court matching state, lights and
      # parking, in file order. It never drops a court for having no slots, and
      # filters.day does not change it. Each slots list is narrowed by
      # filters.time; a closure date, or a court closed now, gives [] for that key.
      def api(filters, instant)
        select(filters).map do |court|
          today = Schedule.status(court, "today", instant)

          {
            "id" => court.id,
            "name" => court.name,
            "city" => court.city,
            "state" => court.state,
            "timezone" => court.timezone,
            "courts" => court.courts,
            "lights" => court.lights,
            "parking" => court.parking,
            "openNow" => Schedule.open_now?(court, instant),
            "status" => today[:status_text],
            "closedReason" => today[:closed_reason],
            "slots" => Filters::DAYS.to_h do |day|
              closed = Schedule.status(court, day, instant)[:closed]
              hhmms = closed ? [] : bucketed_slots(court, day, filters.time, instant).map { |slot| slot[:hhmm] }
              [ day, hhmms ]
            end
          }
        end
      end

      # Parses and shape-checks a decoded courts.json document. Raises
      # MalformedData naming the failing field. Exposed for the load-time tests.
      def build(document)
        raise MalformedData, "courts.json: top level must be an object" unless document.is_a?(Hash)

        hours = build_opening_hours(document["openingHours"])
        list = document["courts"]
        unless list.is_a?(Array) && list.size == COURT_COUNT
          raise MalformedData, "courts.json: courts must be an array of #{COURT_COUNT} courts"
        end

        courts = list.each_with_index.map { |raw, index| build_court(raw, index) }
        check_unique_ids(courts)
        check_launch_cities(courts)

        { courts: courts.freeze, opening_hours: hours }.freeze
      end

      private
        def catalog
          @catalog ||= build(JSON.parse(File.read(PATH)))
        rescue JSON::ParserError => e
          raise MalformedData, "courts.json: invalid JSON (#{e.message})"
        end

        def select(filters)
          all.select do |court|
            (filters.state == "all" || court.state == filters.state) &&
              (!filters.lights || court.lights) &&
              (!filters.parking || court.parking)
          end
        end

        def bucketed_slots(court, day, time, instant)
          Schedule.slots_for(court, day, instant).select { |slot| Filters.in_time_bucket?(slot[:hhmm], time) }
        end

        def build_opening_hours(raw)
          raise MalformedData, "courts.json: openingHours must be an object" unless raw.is_a?(Hash)

          EXPECTED_HOURS.to_h do |key, expected|
            entry = raw[key]
            actual = entry.is_a?(Hash) ? { open: entry["open"], close: entry["close"] } : nil
            unless actual == expected
              raise MalformedData, "courts.json: openingHours.#{key} must be #{expected[:open]}-#{expected[:close]}, got #{entry.inspect}"
            end

            [ key, expected ]
          end.freeze
        end

        def build_court(raw, index)
          raise MalformedData, "courts.json: courts[#{index}] must be an object" unless raw.is_a?(Hash)

          id = raw["id"]
          label = id.is_a?(String) && !id.empty? ? id : "courts[#{index}]"
          fail_field = ->(field, detail) { raise MalformedData, "courts.json: #{label}.#{field} #{detail}" }

          %w[id name city state].each do |field|
            value = raw[field]
            fail_field.call(field, "must be a non-empty string") unless value.is_a?(String) && !value.strip.empty?
          end

          timezone = raw["timezone"]
          unless timezone.is_a?(String) && ActiveSupport::TimeZone[timezone]
            fail_field.call("timezone", "must be a known IANA time zone, got #{timezone.inspect}")
          end

          lat = raw["lat"]
          lon = raw["lon"]
          fail_field.call("lat", "must be a number from -90 to 90") unless coordinate?(lat, 90)
          fail_field.call("lon", "must be a number from -180 to 180") unless coordinate?(lon, 180)

          count = raw["courts"]
          fail_field.call("courts", "must be a positive integer") unless count.is_a?(Integer) && count.positive?

          %w[lights parking].each do |field|
            fail_field.call(field, "must be true or false") unless [ true, false ].include?(raw[field])
          end

          Court.new(
            id: id.dup.freeze,
            name: raw["name"].dup.freeze,
            city: raw["city"].dup.freeze,
            state: raw["state"].dup.freeze,
            timezone: timezone.dup.freeze,
            lat: lat,
            lon: lon,
            courts: count,
            lights: raw["lights"],
            parking: raw["parking"],
            slots: build_slots(raw["slots"], fail_field),
            closures: build_closures(raw["closures"], fail_field)
          )
        end

        def build_slots(raw, fail_field)
          fail_field.call("slots", "must be an object keyed mon..sun") unless raw.is_a?(Hash) && raw.keys.sort == WEEKDAY_KEYS.sort

          WEEKDAY_KEYS.to_h do |day|
            list = raw[day]
            valid = list.is_a?(Array) && list.all? { |hhmm| hhmm.is_a?(String) && Zoned::HHMM.match?(hhmm) }
            fail_field.call("slots.#{day}", "must be an array of HH:MM strings") unless valid

            [ day.to_sym, list.map { |hhmm| hhmm.dup.freeze }.freeze ]
          end.freeze
        end

        def build_closures(raw, fail_field)
          fail_field.call("closures", "must be an array") unless raw.is_a?(Array)

          raw.each_with_index.map do |closure, index|
            unless closure.is_a?(Hash) && real_date?(closure["date"])
              fail_field.call("closures[#{index}].date", "must be a real YYYY-MM-DD date")
            end
            reason = closure["reason"]
            unless reason.is_a?(String) && !reason.strip.empty?
              fail_field.call("closures[#{index}].reason", "must be a non-empty string")
            end

            { date: closure["date"].dup.freeze, reason: reason.dup.freeze }.freeze
          end.freeze
        end

        def coordinate?(value, bound)
          value.is_a?(Numeric) && value.to_f.finite? && value.abs <= bound
        end

        def real_date?(value)
          return false unless value.is_a?(String) && ISO_DATE.match?(value)

          Date.iso8601(value)
          true
        rescue Date::Error
          false
        end

        def check_unique_ids(courts)
          duplicate = courts.map(&:id).tally.find { |_, n| n > 1 }
          raise MalformedData, "courts.json: duplicate court id #{duplicate.first.inspect}" if duplicate
        end

        def check_launch_cities(courts)
          courts.each do |court|
            next if LAUNCH_CITIES[court.city] == court.state

            raise MalformedData, "courts.json: #{court.id}.city/state #{court.city.inspect}/#{court.state.inspect} is not a launch city"
          end

          missing = LAUNCH_CITIES.keys - courts.map(&:city)
          raise MalformedData, "courts.json: no court for launch city #{missing.first.inspect}" if missing.any?
        end
    end

    # Parse and check the file once, when the module loads.
    catalog
  end
end
