ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

Dir[File.expand_path("support/**/*.rb", __dir__)].sort.each { |file| require file }

# The instant the comps were captured at: Tue 17 Nov 2026 17:40 America/Denver.
RALLY_COMP_NOW = "2026-11-17T17:40:00-07:00"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    RALLY_ENV_KEYS = %w[RALLY_NOW WEATHER_URL].freeze

    setup { Rails.cache.clear }

    # Freeze the clock and point the weather client at the local stub, so no
    # test ever calls api.weather.gov. Both are restored after every test.
    setup do
      @rally_saved_env = RALLY_ENV_KEYS.to_h { |key| [ key, ENV.fetch(key, nil) ] }
      ENV["RALLY_NOW"] = RALLY_COMP_NOW
      ENV["WEATHER_URL"] = WeatherStub.url
    end

    teardown do
      @rally_saved_env&.each do |key, value|
        value.nil? ? ENV.delete(key) : ENV[key] = value
      end
    end
  end
end
