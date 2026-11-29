module Api
  # GET /api/conditions: one entry per city, CO, CA, NJ order. Always 200, even
  # when every city's weather is unavailable.
  class ConditionsController < BaseController
    def index
      render json: Rally::Conditions.call(Rally::Clock.now).map { |entry| serialize(entry) }
    end

    private
      def serialize(entry)
        next_open = entry.next_open && { "courtId" => entry.next_open[:court_id], "time" => entry.next_open[:time] }

        {
          "city" => entry.city,
          "state" => entry.state,
          "available" => entry.available,
          "nextOpen" => next_open,
          "tempF" => entry.temp_f,
          "windMph" => entry.wind_mph,
          "rainPct" => entry.rain_pct,
          "verdict" => entry.verdict,
          "updatedAt" => entry.updated_at
        }
      end
  end
end
