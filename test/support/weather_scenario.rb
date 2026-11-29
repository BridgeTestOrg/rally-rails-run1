require "net/http"

# Scenario selection for the weather stub.
#
#   class ApiConditionsWeatherFailOneTest < ActionDispatch::IntegrationTest
#     weather_scenario :weather_fail_one
#   end
#
# The macro adds a setup that points ENV["WEATHER_URL"] at that scenario's stub
# (it runs after test_helper's default setup, which restores the variable after
# every test). Without it the default ok stub applies. A class that uses a
# scenario lives in a file named *_weather_<scenario>_test.rb.
module WeatherScenario
  extend ActiveSupport::Concern

  class_methods do
    def weather_scenario(scenario)
      name = scenario.to_sym
      raise ArgumentError, "unknown weather scenario: #{scenario.inspect}" unless WeatherStub::SCENARIOS.include?(name)

      setup { ENV["WEATHER_URL"] = WeatherStub.url(name) }
    end
  end
end

ActiveSupport::TestCase.include WeatherScenario

# Shared helpers for the /api/conditions request tests.
module ConditionsApiHelpers
  KEYS = %w[city state available nextOpen tempF windMph rainPct verdict updatedAt].freeze
  STATS = %w[tempF windMph rainPct verdict updatedAt].freeze
  NEXT_OPEN = [
    { "courtId" => "northridge-park", "time" => "2026-11-17T18:00:00-07:00" },
    { "courtId" => "ocean-park", "time" => "2026-11-17T17:00:00-08:00" },
    { "courtId" => "pier-a-park", "time" => "2026-11-17T20:30:00-05:00" }
  ].freeze

  def conditions
    get "/api/conditions"
    assert_response :success
    assert_equal "application/json", response.media_type
    response.parsed_body
  end

  # /__hits from the stub the current test points at.
  def stub_hits
    JSON.parse(Net::HTTP.get(URI("#{ENV.fetch('WEATHER_URL')}/__hits")))
  end

  def assert_unavailable(entry, next_open)
    assert_equal KEYS, entry.keys
    refute entry["available"], entry["city"]
    STATS.each { |key| assert_nil entry[key], "#{entry['city']} #{key}" }
    assert_equal next_open, entry["nextOpen"]
  end
end
