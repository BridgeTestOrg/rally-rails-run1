require "test_helper"

# Stamp and next-open wording (AC-5.5). A fixed instant and explicit zones, so
# neither the process TZ nor the machine clock matters.
class LiveHelperTest < ActionView::TestCase
  include ContentHelper
  include LiveHelper

  # Tue 17 Nov 2026, 17:40 in Denver (the comps' instant).
  INSTANT = Time.iso8601("2026-11-17T17:40:00-07:00").utc
  DENVER = "America/Denver".freeze
  NEW_YORK = "America/New_York".freeze
  LOS_ANGELES = "America/Los_Angeles".freeze

  # Loads lib/rally/conditions.rb, which also defines ConditionsEntry.
  Rally::Conditions

  def entry(available: true, updated_at: nil, checked_at: INSTANT, next_open: { court_id: "x", court_name: "X", time: "2026-11-17T18:00:00-07:00" })
    Rally::ConditionsEntry.new(
      city: "Highlands Ranch", state: "CO", available: available, next_open: next_open,
      temp_f: (41 if available), wind_mph: (14 if available), rain_pct: (10 if available),
      verdict: ("breezy" if available),
      updated_at: updated_at && Rally::Zoned.iso_with_offset(updated_at, DENVER),
      time_zone: DENVER, checked_at: Rally::Zoned.iso_with_offset(checked_at, DENVER)
    )
  end

  def slot(court, time) = { court_id: court.parameterize, court_name: court, time: time }

  # ---------- live_stamp_text ----------

  test "a forecast fetched at the instant reads updated just now" do
    assert_equal "National Weather Service · updated just now", live_stamp_text([ entry(updated_at: INSTANT) ], INSTANT)
  end

  test "ages are floored to whole minutes" do
    assert_equal "National Weather Service · updated just now", live_stamp_text([ entry(updated_at: INSTANT - 59) ], INSTANT)
    assert_equal "National Weather Service · updated 1 min ago", live_stamp_text([ entry(updated_at: INSTANT - 60) ], INSTANT)
    assert_equal "National Weather Service · updated 1 min ago", live_stamp_text([ entry(updated_at: INSTANT - 119) ], INSTANT)
  end

  test "a forecast five minutes old reads updated 5 min ago" do
    assert_equal "National Weather Service · updated 5 min ago", live_stamp_text([ entry(updated_at: INSTANT - 300) ], INSTANT)
  end

  test "mixed ages use the oldest available forecast and ignore unavailable cities" do
    entries = [
      entry(updated_at: INSTANT - 120),
      entry(updated_at: INSTANT - 420),
      entry(available: false, checked_at: INSTANT - 3600)
    ]

    assert_equal "National Weather Service · updated 7 min ago", live_stamp_text(entries, INSTANT)
  end

  test "a forecast stamped after the instant clamps to just now" do
    assert_equal "National Weather Service · updated just now", live_stamp_text([ entry(updated_at: INSTANT + 90) ], INSTANT)
  end

  test "with every city unavailable the stamp is last checked, from the newest check" do
    entries = [ entry(available: false, checked_at: INSTANT - 180), entry(available: false, checked_at: INSTANT - 60) ]

    assert_equal "National Weather Service · last checked 1 min ago", live_stamp_text(entries, INSTANT)
    assert_equal "National Weather Service · last checked 0 min ago",
      live_stamp_text([ entry(available: false) ], INSTANT)
  end

  test "with no entries at all (a rescued error) the stamp is last checked 0 min ago" do
    assert_equal "National Weather Service · last checked 0 min ago", live_stamp_text([], INSTANT)
  end

  # ---------- live_next_open_text ----------

  test "no slot reads the no-open-slot copy" do
    assert_equal "No open slots in the next week", live_next_open_text(nil, DENVER, INSTANT)
  end

  test "a slot later today reads Next open: court, time" do
    assert_equal "Next open: Northridge Park, 6:00 pm",
      live_next_open_text(slot("Northridge Park", "2026-11-17T18:00:00-07:00"), DENVER, INSTANT)
  end

  test "a slot on the next local date reads tomorrow" do
    assert_equal "Next open: Northridge Park, tomorrow 9:00 am",
      live_next_open_text(slot("Northridge Park", "2026-11-18T09:00:00-07:00"), DENVER, INSTANT)
  end

  test "a slot on any later date reads its weekday" do
    assert_equal "Next open: Northridge Park, Saturday 10:00 am",
      live_next_open_text(slot("Northridge Park", "2026-11-21T10:00:00-07:00"), DENVER, INSTANT)
  end

  test "the same slot is tomorrow in New York but today in Los Angeles" do
    instant = Time.iso8601("2026-11-17T20:00:00-08:00") # 11 pm in New York
    pier = slot("Pier A Park", "2026-11-18T00:30:00-05:00") # 9:30 pm in Los Angeles

    assert_equal "Next open: Pier A Park, tomorrow 12:30 am", live_next_open_text(pier, NEW_YORK, instant)
    assert_equal "Next open: Pier A Park, 9:30 pm", live_next_open_text(pier, LOS_ANGELES, instant)
  end

  test "dates are compared as local calendar dates across the DST change" do
    # 1 Nov 2026: EDT ends at 2 am. 00:30 EDT and 23:30 EST are 24 hours apart but the same date.
    instant = Time.iso8601("2026-11-01T00:30:00-04:00")

    assert_equal "Next open: Pier A Park, 11:30 pm",
      live_next_open_text(slot("Pier A Park", "2026-11-01T23:30:00-05:00"), NEW_YORK, instant)
    assert_equal "Next open: Pier A Park, tomorrow 12:15 am",
      live_next_open_text(slot("Pier A Park", "2026-11-02T00:15:00-05:00"), NEW_YORK, instant)
  end

  # ---------- live_all_unavailable? and live_verdict_text ----------

  test "all unavailable only when every city with a slot has no forecast" do
    assert live_all_unavailable?([ entry(available: false), entry(available: false) ])
    assert live_all_unavailable?([ entry(available: false), entry(available: false, next_open: nil) ])
    assert_not live_all_unavailable?([ entry(updated_at: INSTANT), entry(available: false) ])
    assert_not live_all_unavailable?([ entry(available: false, next_open: nil), entry(available: false, next_open: nil) ])
    assert_not live_all_unavailable?([])
  end

  test "verdict labels come from live.verdicts, with not_today mapped to notToday" do
    assert_equal "Playable", live_verdict_text("playable")
    assert_equal "Breezy", live_verdict_text("breezy")
    assert_equal "Not today", live_verdict_text("not_today")
    assert_raises(KeyError) { live_verdict_text("stormy") }
  end
end
