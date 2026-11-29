require "test_helper"

# GET /api/conditions with the ok stub (comp 04) at RALLY_NOW.
class ApiConditionsTest < ActionDispatch::IntegrationTest
  include ConditionsApiHelpers

  test "three entries in CO, CA, NJ order with exactly the documented keys and comp 04 values" do
    assert_equal [
      { "city" => "Highlands Ranch", "state" => "CO", "available" => true, "nextOpen" => NEXT_OPEN[0],
        "tempF" => 41, "windMph" => 14, "rainPct" => 10, "verdict" => "breezy", "updatedAt" => "2026-11-17T17:40:00-07:00" },
      { "city" => "Santa Monica", "state" => "CA", "available" => true, "nextOpen" => NEXT_OPEN[1],
        "tempF" => 66, "windMph" => 8, "rainPct" => 0, "verdict" => "playable", "updatedAt" => "2026-11-17T16:40:00-08:00" },
      { "city" => "Hoboken", "state" => "NJ", "available" => true, "nextOpen" => NEXT_OPEN[2],
        "tempF" => 47, "windMph" => 9, "rainPct" => 70, "verdict" => "not_today", "updatedAt" => "2026-11-17T19:40:00-05:00" }
    ], conditions
  end

  test "every city's requests carry the Rally User-Agent" do
    conditions

    assert_equal({ "CO" => "Rally test app (hello@example.com)", "CA" => "Rally test app (hello@example.com)",
                   "NJ" => "Rally test app (hello@example.com)" }, stub_hits["userAgent"])
  end

  test "a second request reuses the cached successes" do
    before = stub_hits
    first = conditions
    after_first = stub_hits
    second = conditions
    after_second = stub_hits

    %w[CO CA NJ].each do |city|
      assert_equal before["points"][city] + 1, after_first["points"][city], city
      assert_equal before["hourly"][city] + 1, after_first["hourly"][city], city
    end
    assert_equal after_first["points"], after_second["points"]
    assert_equal after_first["hourly"], after_second["hourly"]
    assert_equal first, second
  end
end
