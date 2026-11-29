module Rally
  # Whether the weather for a slot's hour is good for pickleball.
  module Verdict
    class << self
      # "not_today" when wind >= 18 mph, rain >= 60% or under 40 F; otherwise
      # "playable" when wind < 12 mph and rain < 30%; otherwise "breezy".
      def call(temp_f:, wind_mph:, rain_pct:)
        return "not_today" if wind_mph >= 18 || rain_pct >= 60 || temp_f < 40
        return "playable" if wind_mph < 12 && rain_pct < 30

        "breezy"
      end
    end
  end
end
