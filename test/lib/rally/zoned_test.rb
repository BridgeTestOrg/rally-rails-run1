require "test_helper"

class Rally::ZonedTest < ActiveSupport::TestCase
  DENVER = "America/Denver"

  setup do
    @saved_tz = ENV["TZ"]
    ENV["TZ"] = "UTC"
  end

  teardown do
    @saved_tz.nil? ? ENV.delete("TZ") : ENV["TZ"] = @saved_tz
  end

  test "local_parts gives the local date, weekday, minutes and seconds" do
    parts = Rally::Zoned.local_parts(Time.iso8601("2026-11-18T00:40:30Z"), DENVER)

    assert_equal({ date: "2026-11-17", weekday: :tue, minutes: (17 * 60) + 40, seconds: 30 }, parts)
  end

  test "local_parts uses each court's zone while the process runs in UTC" do
    instant = Time.iso8601("2026-11-18T00:40:00Z")

    assert_equal "2026-11-18", Rally::Zoned.local_parts(instant, "UTC")[:date]
    assert_equal (16 * 60) + 40, Rally::Zoned.local_parts(instant, "America/Los_Angeles")[:minutes]
    assert_equal (19 * 60) + 40, Rally::Zoned.local_parts(instant, "America/New_York")[:minutes]
  end

  test "Denver is -06:00 on 2026-10-31 and -07:00 on 2026-11-01 (after DST ends)" do
    assert_equal "2026-10-31T12:00:00-06:00",
                 Rally::Zoned.iso_with_offset(Rally::Zoned.zoned_instant("2026-10-31", "12:00", DENVER), DENVER)
    assert_equal "2026-11-01T12:00:00-07:00",
                 Rally::Zoned.iso_with_offset(Rally::Zoned.zoned_instant("2026-11-01", "12:00", DENVER), DENVER)
  end

  test "a wall time in the 2026-03-08 spring-forward gap gives the first valid instant after it" do
    instant = Rally::Zoned.zoned_instant("2026-03-08", "02:30", DENVER)

    assert_equal Time.utc(2026, 3, 8, 9, 0, 0), instant
    assert_equal "2026-03-08T03:00:00-06:00", Rally::Zoned.iso_with_offset(instant, DENVER)
  end

  test "an ambiguous fall-back wall time gives the earlier instant" do
    instant = Rally::Zoned.zoned_instant("2026-11-01", "01:30", DENVER)

    assert_equal "2026-11-01T01:30:00-06:00", Rally::Zoned.iso_with_offset(instant, DENVER)
  end

  test "zoned_instant accepts a Date and returns a UTC Time" do
    instant = Rally::Zoned.zoned_instant(Date.new(2026, 11, 17), "18:00", DENVER)

    assert_equal Time.utc(2026, 11, 18, 1, 0, 0), instant
    assert instant.utc?
  end

  test "iso_with_offset always has seconds and an offset, never Z" do
    assert_equal "2026-11-18T00:40:00+00:00", Rally::Zoned.iso_with_offset(Time.utc(2026, 11, 18, 0, 40), "UTC")
    assert_match(/\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}[+-]\d{2}:\d{2}\z/,
                 Rally::Zoned.iso_with_offset(Time.utc(2026, 11, 18, 0, 40), DENVER))
  end

  test "add_local_days is calendar arithmetic across month, year and DST boundaries" do
    assert_equal "2026-12-01", Rally::Zoned.add_local_days("2026-11-30", 1)
    assert_equal "2027-01-01", Rally::Zoned.add_local_days("2026-12-31", 1)
    assert_equal "2026-11-02", Rally::Zoned.add_local_days("2026-10-31", 2)
    assert_equal "2026-03-09", Rally::Zoned.add_local_days("2026-03-08", 1)
    assert_equal "2026-11-16", Rally::Zoned.add_local_days("2026-11-17", -1)
  end

  test "an unknown zone or a malformed time raises" do
    assert_raises(ArgumentError) { Rally::Zoned.local_parts(Time.utc(2026, 11, 17), "Mars/Olympus") }
    assert_raises(ArgumentError) { Rally::Zoned.zoned_instant("2026-11-17", "24:00", DENVER) }
  end
end
