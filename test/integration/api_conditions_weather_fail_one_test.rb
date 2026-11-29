require "test_helper"

# Comp 06: Hoboken's weather fails, the other cities are unaffected.
class ApiConditionsWeatherFailOneTest < ActionDispatch::IntegrationTest
  include ConditionsApiHelpers
  weather_scenario :weather_fail_one

  test "Hoboken is unavailable on two requests and retried each time; CO and CA are cached" do
    before = stub_hits
    first = conditions
    after_first = stub_hits
    second = conditions
    after_second = stub_hits

    [ first, second ].each do |entries|
      assert_equal %w[CO CA NJ], entries.map { |entry| entry["state"] }
      assert_equal [ true, true ], entries.first(2).map { |entry| entry["available"] }
      assert_equal [ "breezy", "playable" ], entries.first(2).map { |entry| entry["verdict"] }
      assert_unavailable entries.last, NEXT_OPEN[2]
      assert_equal "pier-a-park", entries.last["nextOpen"]["courtId"]
    end

    assert_equal before["points"]["NJ"] + 1, after_first["points"]["NJ"]
    assert_equal after_first["points"]["NJ"] + 1, after_second["points"]["NJ"]
    assert_equal before["hourly"]["NJ"], after_second["hourly"]["NJ"]
    %w[CO CA].each do |city|
      assert_equal after_first["points"][city], after_second["points"][city], city
      assert_equal after_first["hourly"][city], after_second["hourly"][city], city
    end
  end
end
