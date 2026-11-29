require "test_helper"

class Rally::FiltersTest < ActiveSupport::TestCase
  DEFAULTS = { state: "all", day: "today", time: "any", lights: false, parking: false }.freeze

  test "defaults are all, today, any, false, false" do
    assert_equal DEFAULTS, Rally::Filters.parse({}).to_h
    assert_equal DEFAULTS, Rally::Filters.parse(nil).to_h
  end

  test "valid values from a string-keyed or symbol-keyed hash" do
    expected = { state: "CA", day: "sat", time: "eve", lights: true, parking: true }

    assert_equal expected, Rally::Filters.parse("state" => "CA", "day" => "sat", "time" => "eve", "lights" => "1", "parking" => "1").to_h
    assert_equal expected, Rally::Filters.parse(state: "CA", day: "sat", time: "eve", lights: "1", parking: "1").to_h
  end

  test "unpermitted ActionController::Parameters are read key by key" do
    params = ActionController::Parameters.new("state" => "NJ", "day" => "tomorrow", "time" => "am", "lights" => "1", "extra" => "x")

    assert_equal({ state: "NJ", day: "tomorrow", time: "am", lights: true, parking: false }, Rally::Filters.parse(params).to_h)
  end

  test "unknown or invalid values fall back to the defaults" do
    params = { "state" => "co", "day" => "monday", "time" => "night", "lights" => "true", "parking" => "yes" }

    assert_equal DEFAULTS, Rally::Filters.parse(params).to_h
  end

  test "an array value uses its first element" do
    params = ActionController::Parameters.new("state" => [ "CO", "CA" ], "day" => [ "sat" ], "lights" => [ "1", "0" ])

    assert_equal({ state: "CO", day: "sat", time: "any", lights: true, parking: false }, Rally::Filters.parse(params).to_h)
  end

  test "lights and parking are true only for the exact value 1" do
    [ "0", "on", "true", " 1", "1 ", "" ].each do |value|
      refute Rally::Filters.parse("lights" => value).lights, value.inspect
    end
    assert Rally::Filters.parse("lights" => "1").lights
  end

  test "parse never raises on odd input" do
    [ { "state" => { "nested" => "CO" } }, { "day" => 7 }, { "time" => nil }, "not a hash",
      ActionController::Parameters.new("state" => { "a" => "b" }) ].each do |params|
      assert_equal DEFAULTS, Rally::Filters.parse(params).to_h
    end
  end

  test "time buckets at 11:59, 12:00, 16:59 and 17:00" do
    assert Rally::Filters.in_time_bucket?("11:59", "am")
    refute Rally::Filters.in_time_bucket?("12:00", "am")
    assert Rally::Filters.in_time_bucket?("12:00", "pm")
    assert Rally::Filters.in_time_bucket?("16:59", "pm")
    refute Rally::Filters.in_time_bucket?("17:00", "pm")
    refute Rally::Filters.in_time_bucket?("16:59", "eve")
    assert Rally::Filters.in_time_bucket?("17:00", "eve")
    %w[00:00 11:59 12:00 23:59].each { |hhmm| assert Rally::Filters.in_time_bucket?(hhmm, "any") }
  end
end
