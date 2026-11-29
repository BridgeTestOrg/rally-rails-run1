require "test_helper"
require "net/http"

# Covers the shared test harness itself: the local weather stub and the
# per-test RALLY_NOW / WEATHER_URL setup and restoration.
class TestHarnessTest < ActiveSupport::TestCase
  test "every test runs with the frozen comp clock and the stub weather URL" do
    assert_equal RALLY_COMP_NOW, ENV["RALLY_NOW"]
    assert_equal WeatherStub.url, ENV["WEATHER_URL"]
    assert_match %r{\Ahttp://127\.0\.0\.1:\d+\z}, WeatherStub.url
  end

  test "weather stub answers GET /healthz with 200" do
    response = Net::HTTP.get_response(URI("#{WeatherStub.url}/healthz"))

    assert_equal "200", response.code
    assert_equal "ok", JSON.parse(response.body)["status"]
  end

  test "weather stub answers any other path with a JSON 404" do
    response = Net::HTTP.get_response(URI("#{WeatherStub.url}/points/39.5,-104.9"))

    assert_equal "404", response.code
    assert_equal "application/json", response["content-type"]
    assert_equal "not_found", JSON.parse(response.body)["error"]
  end

  test "weather stub counts every request" do
    before = WeatherStub.request_count
    2.times { Net::HTTP.get_response(URI("#{WeatherStub.url}/healthz")) }
    Net::HTTP.get_response(URI("#{WeatherStub.url}/nope"))

    assert_equal before + 3, WeatherStub.request_count
  end

  test "RALLY_NOW and WEATHER_URL are restored after a test, even one that fails" do
    probe = Class.new(ActiveSupport::TestCase) do
      def self.name = "HarnessRestoreProbe"

      test "changes the settings and fails" do
        ENV["RALLY_NOW"] = "2030-01-01T00:00:00Z"
        ENV["WEATHER_URL"] = "http://example.invalid"
        raise "deliberate failure"
      end
    end
    Minitest::Runnable.runnables.delete(probe)

    ENV["RALLY_NOW"] = "2026-01-02T03:04:05Z"
    ENV.delete("WEATHER_URL")

    result = probe.new("test_changes_the_settings_and_fails").run

    refute result.passed?
    assert_equal "2026-01-02T03:04:05Z", ENV["RALLY_NOW"]
    assert_nil ENV["WEATHER_URL"]
  end
end
