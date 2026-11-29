require "test_helper"

class Rally::VerdictTest < ActiveSupport::TestCase
  def verdict(temp_f: 60, wind_mph: 5, rain_pct: 0)
    Rally::Verdict.call(temp_f: temp_f, wind_mph: wind_mph, rain_pct: rain_pct)
  end

  test "temperature boundary at 39/40 F" do
    assert_equal "not_today", verdict(temp_f: 39)
    assert_equal "playable", verdict(temp_f: 40)
  end

  test "wind boundaries at 11/12 and 17/18 mph" do
    assert_equal "playable", verdict(wind_mph: 11)
    assert_equal "breezy", verdict(wind_mph: 12)
    assert_equal "breezy", verdict(wind_mph: 17)
    assert_equal "not_today", verdict(wind_mph: 18)
  end

  test "rain boundaries at 29/30 and 59/60 percent" do
    assert_equal "playable", verdict(rain_pct: 29)
    assert_equal "breezy", verdict(rain_pct: 30)
    assert_equal "breezy", verdict(rain_pct: 59)
    assert_equal "not_today", verdict(rain_pct: 60)
  end

  test "not_today wins over every other rule" do
    assert_equal "not_today", verdict(temp_f: 39, wind_mph: 0, rain_pct: 0)
    assert_equal "not_today", verdict(temp_f: 80, wind_mph: 5, rain_pct: 60)
  end

  test "the comp 04 values" do
    assert_equal "breezy", verdict(temp_f: 41, wind_mph: 14, rain_pct: 10)
    assert_equal "playable", verdict(temp_f: 66, wind_mph: 8, rain_pct: 0)
    assert_equal "not_today", verdict(temp_f: 47, wind_mph: 9, rain_pct: 70)
  end
end
