module Rally
  # Local-time formatting per content.formats. Every method takes the IANA zone
  # explicitly; nothing here reads the process time zone or Time.zone.
  module Format
    class << self
      # "6:00 pm"
      def time(instant, time_zone)
        local(instant, time_zone).strftime("%-l:%M %P")
      end

      # "10 pm"
      def hour(instant, time_zone)
        local(instant, time_zone).strftime("%-l %P")
      end

      # "2 Nov"
      def date(instant, time_zone)
        local(instant, time_zone).strftime("%-d %b")
      end

      # "Saturday"
      def weekday(instant, time_zone)
        local(instant, time_zone).strftime("%A")
      end

      private
        def local(instant, time_zone)
          zone = ActiveSupport::TimeZone[time_zone.to_s]
          raise ArgumentError, "unknown time zone: #{time_zone.inspect}" unless zone

          instant.in_time_zone(zone)
        end
    end
  end
end
