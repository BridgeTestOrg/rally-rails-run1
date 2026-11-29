require "date"

module Rally
  # Pure local-time helpers. Every method takes the IANA zone explicitly and
  # never reads the process time zone, Time.zone or a clock.
  module Zoned
    WEEKDAYS = %i[sun mon tue wed thu fri sat].freeze
    ISO_FORMAT = "%Y-%m-%dT%H:%M:%S%:z".freeze
    HHMM = /\A([01]\d|2[0-3]):([0-5]\d)\z/

    class << self
      # { date: "YYYY-MM-DD", weekday: :mon..:sun, minutes: minutes since local
      # midnight, seconds: seconds within the minute }
      def local_parts(instant, tz)
        local = instant.in_time_zone(zone(tz))
        {
          date: local.strftime("%Y-%m-%d"),
          weekday: WEEKDAYS[local.wday],
          minutes: (local.hour * 60) + local.min,
          seconds: local.sec
        }
      end

      # The instant of the wall-clock time local_date hh:mm in tz, as a UTC Time.
      # A wall time inside a spring-forward gap gives the first valid instant
      # after the gap (the transition itself). An ambiguous fall-back wall time
      # gives the earlier instant.
      def zoned_instant(local_date, hhmm, tz)
        date = to_date(local_date)
        hour, minute = parse_hhmm(hhmm)
        wall = Time.utc(date.year, date.month, date.day, hour, minute, 0)
        tzinfo = zone(tz).tzinfo

        begin
          tzinfo.local_to_utc(wall, true).utc
        rescue TZInfo::PeriodNotFound
          gap_end(tzinfo, wall)
        end
      end

      # "2026-11-17T18:00:00-07:00": seconds always present, never "Z".
      def iso_with_offset(instant, tz)
        instant.in_time_zone(zone(tz)).strftime(ISO_FORMAT)
      end

      # Calendar arithmetic on local dates ("YYYY-MM-DD" in, "YYYY-MM-DD" out).
      def add_local_days(local_date, n)
        (to_date(local_date) + n).strftime("%Y-%m-%d")
      end

      # :mon..:sun for a local date.
      def weekday_of(local_date)
        WEEKDAYS[to_date(local_date).wday]
      end

      def zone(tz)
        found = ActiveSupport::TimeZone[tz.to_s]
        raise ArgumentError, "unknown time zone: #{tz.inspect}" unless found

        found
      end

      def parse_hhmm(hhmm)
        match = HHMM.match(hhmm.to_s)
        raise ArgumentError, "invalid HH:MM time: #{hhmm.inspect}" unless match

        [ match[1].to_i, match[2].to_i ]
      end

      private
        def to_date(local_date)
          local_date.is_a?(Date) ? local_date : Date.iso8601(local_date.to_s)
        end

        # The transition instant that skips over the given (nonexistent) wall time.
        def gap_end(tzinfo, wall)
          from = wall - 2.days
          to = wall + 2.days
          transition = tzinfo.transitions_up_to(to, from).find do |t|
            before = t.at.to_time + t.previous_offset.observed_utc_offset
            after = t.at.to_time + t.offset.observed_utc_offset
            before.utc <= wall && wall < after.utc
          end
          raise ArgumentError, "no transition found for #{wall.strftime('%F %R')} in #{tzinfo.identifier}" unless transition

          transition.at.to_time.utc
        end
    end
  end
end
