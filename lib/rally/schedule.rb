module Rally
  # Pure schedule rules. Every method takes the instant explicitly and works in
  # the court's own time zone (court.timezone), never the server's.
  module Schedule
    SEARCH_DAYS = 7

    class << self
      # { open: "07:00", close: "22:00" } with lights, close "19:00" without.
      def hours(court)
        Courts.opening_hours[court.lights ? "withLights" : "withoutLights"]
      end

      # The closure ({ date:, reason: }) for that local date, or nil.
      def closure_on(court, local_date)
        date = local_date.to_s
        court.closures.find { |closure| closure[:date] == date }
      end

      # The court's local date for day: "today", "tomorrow" (+1) or "sat" (the
      # coming Saturday, or today when it is already Saturday locally).
      def target_date(day, court, instant)
        today = Zoned.local_parts(instant, court.timezone)
        case day.to_s
        when "today" then today[:date]
        when "tomorrow" then Zoned.add_local_days(today[:date], 1)
        when "sat"
          days_ahead = (Zoned::WEEKDAYS.index(:sat) - Zoned::WEEKDAYS.index(today[:weekday])) % 7
          Zoned.add_local_days(today[:date], days_ahead)
        else
          raise ArgumentError, "unknown day: #{day.inspect}"
        end
      end

      # [{ hhmm: "18:00", at: "2026-11-17T18:00:00-07:00" }] for that day. [] on
      # a closure date. When the target is the court's local today, only slots
      # that start strictly after instant (to the second) are kept.
      def slots_for(court, day, instant)
        target = target_date(day, court, instant)
        return [] if closure_on(court, target)

        today = target == Zoned.local_parts(instant, court.timezone)[:date]
        court.slots.fetch(Zoned.weekday_of(target)).filter_map do |hhmm|
          start = Zoned.zoned_instant(target, hhmm, court.timezone)
          next if today && start <= instant

          { hhmm: hhmm, at: Zoned.iso_with_offset(start, court.timezone) }
        end
      end

      # Local time at or after opening, before closing, and no closure today.
      def open_now?(court, instant)
        parts = Zoned.local_parts(instant, court.timezone)
        return false if closure_on(court, parts[:date])

        now = local_seconds(parts)
        now >= seconds_of(hours(court)[:open]) && now < seconds_of(hours(court)[:close])
      end

      # { closed:, status_text:, closed_reason: } for the court on day.
      def status(court, day, instant)
        target = target_date(day, court, instant)
        tz = court.timezone

        if (closure = closure_on(court, target))
          day_name = Format.weekday(Zoned.zoned_instant(target, "12:00", tz), tz)
          return result(true, Content.fill(copy("statusClosure"), dayName: day_name, reason: closure[:reason]), closure[:reason])
        end

        parts = Zoned.local_parts(instant, tz)
        unless target == parts[:date]
          return result(false, copy(court.lights ? "statusHoursWithLights" : "statusHoursWithoutLights"), nil)
        end

        now = local_seconds(parts)
        close = hours(court)[:close]
        if now >= seconds_of(close)
          result(true, copy("statusClosedNow"), nil)
        elsif now >= seconds_of(hours(court)[:open])
          closes_at = Zoned.zoned_instant(target, close, tz)
          result(false, Content.fill(copy("statusOpenUntil"), time: Format.hour(closes_at, tz)), nil)
        else
          result(false, copy("statusClosedNow"), nil)
        end
      end

      # The earliest slot strictly after instant across the city's courts,
      # scanning local days 0..7 and skipping closure dates, as
      # { court_id:, court_name:, time: "ISO with offset" }, or nil. Ties go to
      # file order.
      def next_open_for_city(courts, instant)
        best = nil

        courts.each do |court|
          today = Zoned.local_parts(instant, court.timezone)[:date]
          (0..SEARCH_DAYS).each do |offset|
            date = Zoned.add_local_days(today, offset)
            next if closure_on(court, date)

            court.slots.fetch(Zoned.weekday_of(date)).each do |hhmm|
              start = Zoned.zoned_instant(date, hhmm, court.timezone)
              next unless start > instant
              next if best && start >= best[:start]

              best = { start: start, court: court }
            end
          end
        end

        return nil unless best

        {
          court_id: best[:court].id,
          court_name: best[:court].name,
          time: Zoned.iso_with_offset(best[:start], best[:court].timezone)
        }
      end

      private
        def result(closed, status_text, closed_reason)
          { closed: closed, status_text: status_text, closed_reason: closed_reason }
        end

        def copy(key)
          Content.get("finder.#{key}")
        end

        def local_seconds(parts)
          (parts[:minutes] * 60) + parts[:seconds]
        end

        def seconds_of(hhmm)
          hour, minute = Zoned.parse_hhmm(hhmm)
          ((hour * 60) + minute) * 60
        end
    end
  end
end
