require "test_helper"

# Every stub request waits 4 s, past the 3 s per-city budget.
class ApiConditionsWeatherTimeoutTest < ActionDispatch::IntegrationTest
  include ConditionsApiHelpers
  weather_scenario :weather_timeout

  test "answers in under 4 s with every city unavailable, and retries every city next time" do
    get "/api/courts" # warm-up
    assert_response :success

    before = stub_hits
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    entries = conditions
    elapsed_ms = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000

    assert_operator elapsed_ms, :<, 4000 # one after another would take at least 9 s
    entries.zip(NEXT_OPEN).each { |entry, next_open| assert_unavailable entry, next_open }

    after_first = stub_hits
    %w[CO CA NJ].each { |city| assert_equal before["points"][city] + 1, after_first["points"][city], city }

    conditions
    after_second = stub_hits
    %w[CO CA NJ].each { |city| assert_equal after_first["points"][city] + 1, after_second["points"][city], city }
  end
end
