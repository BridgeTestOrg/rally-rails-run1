require "test_helper"

class Rally::ClockTest < ActiveSupport::TestCase
  test "RALLY_NOW with an offset is returned as that instant in UTC" do
    ENV["RALLY_NOW"] = "2026-11-17T17:40:00-07:00"
    now = Rally::Clock.now

    assert_kind_of Time, now
    assert_equal Time.utc(2026, 11, 18, 0, 40, 0), now
    assert_predicate now, :utc?
  end

  test "a Z offset is accepted" do
    ENV["RALLY_NOW"] = "2026-11-18T00:40:00Z"
    assert_equal Time.utc(2026, 11, 18, 0, 40, 0), Rally::Clock.now
  end

  test "RALLY_NOW is read on every call" do
    ENV["RALLY_NOW"] = "2026-11-17T17:40:00-07:00"
    first = Rally::Clock.now
    ENV["RALLY_NOW"] = "2026-11-21T09:00:00-08:00"

    refute_equal first, Rally::Clock.now
    assert_equal Time.utc(2026, 11, 21, 17, 0, 0), Rally::Clock.now
  end

  test "without RALLY_NOW the system time is used" do
    ENV.delete("RALLY_NOW")
    fixed = Time.utc(2031, 5, 6, 7, 8, 9)

    travel_to(fixed) do
      assert_equal fixed, Rally::Clock.now
    end
  end

  test "RALLY_NOW without an offset raises ArgumentError naming RALLY_NOW" do
    ENV["RALLY_NOW"] = "2026-11-17T17:40:00"
    error = assert_raises(ArgumentError) { Rally::Clock.now }
    assert_includes error.message, "RALLY_NOW"
  end

  test "an unparseable RALLY_NOW raises ArgumentError naming RALLY_NOW" do
    [ "garbage", "garbage+07:00", "", "2026-13-45T99:99:99Z" ].each do |value|
      ENV["RALLY_NOW"] = value
      error = assert_raises(ArgumentError, "expected #{value.inspect} to be rejected") { Rally::Clock.now }
      assert_includes error.message, "RALLY_NOW"
    end
  end

  test "Rally::Clock is the only clock read in app/ and lib/" do
    forbidden = /\b(?:Time\.now|Time\.current|Time\.zone\.now|Date\.today|DateTime\.now)\b/
    clock_file = Rails.root.join("lib/rally/clock.rb").to_s

    offenders = Dir[Rails.root.join("{app,lib}/**/*.{rb,erb,rake}")].reject { |path| path == clock_file }.flat_map do |path|
      File.readlines(path).each_with_index.filter_map do |line, index|
        "#{path.delete_prefix("#{Rails.root}/")}:#{index + 1}: #{line.strip}" if line.match?(forbidden)
      end
    end

    assert_empty offenders, "Use Rally::Clock.now instead:\n#{offenders.join("\n")}"
  end
end
