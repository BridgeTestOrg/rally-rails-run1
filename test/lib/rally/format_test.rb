require "test_helper"

class Rally::FormatTest < ActiveSupport::TestCase
  DENVER = "America/Denver"

  test "time is 12-hour with two-digit minutes and lowercase am/pm in local time" do
    assert_equal "6:00 pm", Rally::Format.time(Time.utc(2026, 11, 18, 1, 0), DENVER)
  end

  test "time handles midnight and noon" do
    assert_equal "12:00 am", Rally::Format.time(Time.utc(2026, 11, 17, 7, 0), DENVER)
    assert_equal "12:00 pm", Rally::Format.time(Time.utc(2026, 11, 17, 19, 0), DENVER)
  end

  test "hour is the hour only" do
    assert_equal "10 pm", Rally::Format.hour(Time.utc(2026, 11, 18, 5, 0), DENVER)
    assert_equal "7 am", Rally::Format.hour(Time.utc(2026, 11, 17, 15, 0), "America/Los_Angeles")
  end

  test "date uses the local date when it differs from the UTC date" do
    instant = Time.utc(2026, 11, 3, 2, 0) # 2 Nov 19:00 in Denver
    assert_equal "2 Nov", Rally::Format.date(instant, DENVER)
    assert_equal "3 Nov", Rally::Format.date(instant, "UTC")
  end

  test "weekday is the full local weekday name" do
    assert_equal "Saturday", Rally::Format.weekday(Time.utc(2026, 11, 22, 4, 0), DENVER) # Sat 21 Nov 21:00
  end

  test "output uses plain ASCII spaces only" do
    values = [
      Rally::Format.time(Time.utc(2026, 11, 18, 1, 0), DENVER),
      Rally::Format.hour(Time.utc(2026, 11, 18, 5, 0), DENVER),
      Rally::Format.date(Time.utc(2026, 11, 3, 2, 0), DENVER)
    ]
    values.each do |value|
      refute_includes value, " "
      refute_includes value, " "
      assert value.ascii_only?, "#{value.inspect} is not ASCII"
    end
  end

  test "an unknown time zone raises ArgumentError" do
    assert_raises(ArgumentError) { Rally::Format.time(Time.utc(2026, 11, 18), "Mars/Olympus") }
  end

  test "results do not depend on the process time zone" do
    instant = Time.utc(2026, 11, 18, 1, 0)
    expected = [ "6:00 pm", "6 pm", "17 Nov", "Tuesday" ]

    [ "UTC", "America/New_York" ].each do |tz|
      with_process_tz(tz) do
        assert_equal expected, [
          Rally::Format.time(instant, DENVER), Rally::Format.hour(instant, DENVER),
          Rally::Format.date(instant, DENVER), Rally::Format.weekday(instant, DENVER)
        ]
        assert_equal "6:00 pm", Rally::Format.time(instant.getlocal, DENVER)
      end
    end
  end

  private
    def with_process_tz(tz)
      saved = ENV.fetch("TZ", nil)
      ENV["TZ"] = tz
      yield
    ensure
      saved.nil? ? ENV.delete("TZ") : ENV["TZ"] = saved
    end
end
