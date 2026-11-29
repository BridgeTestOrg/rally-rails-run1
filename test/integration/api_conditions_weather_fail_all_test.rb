require "test_helper"

# Comp 07: every city's weather fails.
class ApiConditionsWeatherFailAllTest < ActionDispatch::IntegrationTest
  include ConditionsApiHelpers
  weather_scenario :weather_fail_all

  test "every city is unavailable with nextOpen set, and the status is 200" do
    entries = conditions

    assert_response 200
    assert_equal %w[CO CA NJ], entries.map { |entry| entry["state"] }
    entries.zip(NEXT_OPEN).each { |entry, next_open| assert_unavailable entry, next_open }
  end

  test "failures are not cached: the next request asks again" do
    conditions
    before = stub_hits
    conditions

    %w[CO CA NJ].each { |city| assert_equal before["points"][city] + 1, stub_hits["points"][city], city }
  end
end
