require "test_helper"

class Rally::ScheduleTest < ActiveSupport::TestCase
  NOW = Time.iso8601("2026-11-17T17:40:00-07:00") # Tuesday, the comp instant

  setup do
    @saved_tz = ENV["TZ"]
    ENV["TZ"] = "UTC"
  end

  teardown do
    @saved_tz.nil? ? ENV.delete("TZ") : ENV["TZ"] = @saved_tz
  end

  def court(id)
    Rally::Courts.all.find { |c| c.id == id } || flunk("no court #{id}")
  end

  def city(name)
    Rally::Courts.all.select { |c| c.city == name }
  end

  def custom(id, slots:, closures: [], base: "northridge-park")
    week = Rally::Courts::WEEKDAY_KEYS.to_h { |day| [ day.to_sym, [].freeze ] }
    court(base).with(id: id, name: id.titleize, slots: week.merge(slots), closures: closures)
  end

  test "hours are 07:00-22:00 with lights and 07:00-19:00 without" do
    assert_equal({ open: "07:00", close: "22:00" }, Rally::Schedule.hours(court("northridge-park")))
    assert_equal({ open: "07:00", close: "19:00" }, Rally::Schedule.hours(court("redstone-park")))
  end

  test "closure_on matches the local date only" do
    memorial = court("memorial-park")

    assert_equal "resurfacing", Rally::Schedule.closure_on(memorial, "2026-11-21")[:reason]
    assert_nil Rally::Schedule.closure_on(memorial, "2026-11-20")
    assert_nil Rally::Schedule.closure_on(court("ocean-park"), "2026-11-21")
  end

  test "a closure follows the court's local date, not the UTC date" do
    memorial = court("memorial-park")
    instant = Time.iso8601("2026-11-21T07:30:00Z") # Fri 20 Nov 23:30 in Los Angeles, already 21 Nov in UTC

    assert_equal "2026-11-20", Rally::Schedule.target_date("today", memorial, instant)
    refute Rally::Schedule.status(memorial, "today", instant)[:closed_reason]
    assert_equal [], Rally::Schedule.slots_for(memorial, "tomorrow", instant)
    assert_equal "resurfacing", Rally::Schedule.status(memorial, "tomorrow", instant)[:closed_reason]
  end

  test "open_now? is false on a closure date even inside opening hours" do
    instant = Time.iso8601("2026-11-21T10:00:00-08:00")

    refute Rally::Schedule.open_now?(court("memorial-park"), instant)
    assert Rally::Schedule.open_now?(court("ocean-park"), instant)
  end

  test "open_now? uses each court's local time while the process is in UTC" do
    assert Rally::Schedule.open_now?(court("northridge-park"), NOW)    # 17:40 Denver
    assert Rally::Schedule.open_now?(court("redstone-park"), NOW)      # 17:40 Denver, closes 19:00
    assert Rally::Schedule.open_now?(court("ocean-park"), NOW)         # 16:40 Los Angeles
    assert Rally::Schedule.open_now?(court("pier-a-park"), NOW)        # 19:40 New York, closes 22:00
    refute Rally::Schedule.open_now?(court("church-square-park"), NOW) # 19:40 New York, closed at 19:00
  end

  test "open_now? opens at 07:00:00 and closes at the closing second" do
    northridge = court("northridge-park")

    refute Rally::Schedule.open_now?(northridge, Time.iso8601("2026-11-17T06:59:59-07:00"))
    assert Rally::Schedule.open_now?(northridge, Time.iso8601("2026-11-17T07:00:00-07:00"))
    assert Rally::Schedule.open_now?(northridge, Time.iso8601("2026-11-17T21:59:59-07:00"))
    refute Rally::Schedule.open_now?(northridge, Time.iso8601("2026-11-17T22:00:00-07:00"))
  end

  test "target_date resolves today, tomorrow and the coming Saturday locally" do
    northridge = court("northridge-park")

    assert_equal "2026-11-17", Rally::Schedule.target_date("today", northridge, NOW)
    assert_equal "2026-11-18", Rally::Schedule.target_date("tomorrow", northridge, NOW)
    assert_equal "2026-11-21", Rally::Schedule.target_date("sat", northridge, NOW)
    assert_equal "2026-11-21", Rally::Schedule.target_date(:sat, northridge, Time.iso8601("2026-11-21T08:00:00-07:00"))
    assert_equal "2026-11-28", Rally::Schedule.target_date("sat", northridge, Time.iso8601("2026-11-22T08:00:00-07:00"))
  end

  test "slots_for today keeps only slots strictly after the instant, to the second" do
    northridge = court("northridge-park")

    kept = Rally::Schedule.slots_for(northridge, "today", Time.iso8601("2026-11-17T17:59:30-07:00"))
    assert_equal %w[18:00 20:30], kept.map { |slot| slot[:hhmm] }

    at_start = Rally::Schedule.slots_for(northridge, "today", Time.iso8601("2026-11-17T18:00:00-07:00"))
    assert_equal %w[20:30], at_start.map { |slot| slot[:hhmm] }
  end

  test "slots_for gives hhmm and an ISO instant with the court's offset" do
    slots = Rally::Schedule.slots_for(court("northridge-park"), "today", NOW)

    assert_equal [ { hhmm: "18:00", at: "2026-11-17T18:00:00-07:00" },
                   { hhmm: "20:30", at: "2026-11-17T20:30:00-07:00" } ], slots
  end

  test "slots_for another day lists that weekday's slots in full" do
    tomorrow = Rally::Schedule.slots_for(court("northridge-park"), "tomorrow", NOW)

    assert_equal [ { hhmm: "07:30", at: "2026-11-18T07:30:00-07:00" },
                   { hhmm: "17:00", at: "2026-11-18T17:00:00-07:00" } ], tomorrow
  end

  test "slots_for is empty on a closure date" do
    assert_equal [], Rally::Schedule.slots_for(court("memorial-park"), "sat", NOW)
  end

  test "Saturday is today when it is already Saturday locally, and past slots are dropped" do
    northridge = court("northridge-park")

    early = Rally::Schedule.slots_for(northridge, "sat", Time.iso8601("2026-11-21T08:30:00-07:00"))
    assert_equal %w[09:00 14:00], early.map { |slot| slot[:hhmm] }

    later = Rally::Schedule.slots_for(northridge, "sat", Time.iso8601("2026-11-21T09:00:00-07:00"))
    assert_equal %w[14:00], later.map { |slot| slot[:hhmm] }

    assert_equal "Open until 10 pm", Rally::Schedule.status(northridge, "sat", Time.iso8601("2026-11-21T09:00:00-07:00"))[:status_text]
  end

  test "frozen comp state: Church Square closed, the others open, Redstone open with no slots left" do
    statuses = Rally::Courts.all.to_h { |c| [ c.id, Rally::Schedule.status(c, "today", NOW) ] }

    assert statuses["church-square-park"][:closed]
    assert_equal "Closed now · opens 7 am", statuses["church-square-park"][:status_text]
    (statuses.keys - [ "church-square-park" ]).each { |id| refute statuses[id][:closed], id }

    redstone = court("redstone-park")
    assert Rally::Schedule.open_now?(redstone, NOW)
    assert_equal "Open until 7 pm", statuses["redstone-park"][:status_text]
    assert_equal [], Rally::Schedule.slots_for(redstone, "today", NOW)
  end

  test "status: a closure on the target date names the weekday and reason" do
    status = Rally::Schedule.status(court("memorial-park"), "sat", NOW)

    assert_equal({ closed: true, status_text: "Closed Saturday for resurfacing", closed_reason: "resurfacing" }, status)
  end

  test "status: today at or after close is closed now" do
    status = Rally::Schedule.status(court("northridge-park"), "today", Time.iso8601("2026-11-17T22:00:00-07:00"))

    assert_equal({ closed: true, status_text: "Closed now · opens 7 am", closed_reason: nil }, status)
  end

  test "status: today while open says open until the local closing hour" do
    assert_equal({ closed: false, status_text: "Open until 10 pm", closed_reason: nil },
                 Rally::Schedule.status(court("northridge-park"), "today", NOW))
    assert_equal "Open until 7 pm", Rally::Schedule.status(court("redstone-park"), "today", NOW)[:status_text]
  end

  test "status: today before 07:00 is closed now but not closed, and slots are still listed" do
    instant = Time.iso8601("2026-11-17T06:30:00-07:00")
    northridge = court("northridge-park")

    assert_equal({ closed: false, status_text: "Closed now · opens 7 am", closed_reason: nil },
                 Rally::Schedule.status(northridge, "today", instant))
    assert_equal %w[09:00 18:00 20:30], Rally::Schedule.slots_for(northridge, "today", instant).map { |s| s[:hhmm] }
  end

  test "status: any other day gives the day's hours" do
    assert_equal({ closed: false, status_text: "Open 7 am to 10 pm", closed_reason: nil },
                 Rally::Schedule.status(court("northridge-park"), "tomorrow", NOW))
    assert_equal "Open 7 am to 7 pm", Rally::Schedule.status(court("church-square-park"), "tomorrow", NOW)[:status_text]
  end

  test "next open slot: the three comp values" do
    assert_equal({ court_id: "northridge-park", court_name: "Northridge Park", time: "2026-11-17T18:00:00-07:00" },
                 Rally::Schedule.next_open_for_city(city("Highlands Ranch"), NOW))
    assert_equal({ court_id: "ocean-park", court_name: "Ocean Park", time: "2026-11-17T17:00:00-08:00" },
                 Rally::Schedule.next_open_for_city(city("Santa Monica"), NOW))
    assert_equal({ court_id: "pier-a-park", court_name: "Pier A Park", time: "2026-11-17T20:30:00-05:00" },
                 Rally::Schedule.next_open_for_city(city("Hoboken"), NOW))
  end

  test "next open slot skips a closure day" do
    instant = Time.iso8601("2026-11-20T21:30:00-08:00") # after Memorial's last Friday slot

    result = Rally::Schedule.next_open_for_city([ court("memorial-park") ], instant)

    assert_equal "2026-11-22T11:00:00-08:00", result[:time] # Saturday 21 Nov is closed
  end

  test "next open slot searches local days 0 through 7 and returns nil past that" do
    weekly = custom("weekly", slots: { tue: [ "09:00" ] })

    assert_equal "2026-11-24T09:00:00-07:00", Rally::Schedule.next_open_for_city([ weekly ], NOW)[:time]

    closed_next_week = weekly.with(closures: [ { date: "2026-11-24", reason: "maintenance" } ])
    assert_nil Rally::Schedule.next_open_for_city([ closed_next_week ], NOW)
  end

  test "next open slot breaks ties by file order" do
    first = custom("first", slots: { tue: [ "18:00" ] })
    second = custom("second", slots: { tue: [ "18:00" ] })

    assert_equal "first", Rally::Schedule.next_open_for_city([ first, second ], NOW)[:court_id]
    assert_equal "second", Rally::Schedule.next_open_for_city([ second, first ], NOW)[:court_id]
  end

  test "next open slot is strictly after the instant" do
    exactly = Time.iso8601("2026-11-17T18:00:00-07:00")

    assert_equal "2026-11-17T20:30:00-07:00", Rally::Schedule.next_open_for_city([ court("northridge-park") ], exactly)[:time]
  end
end
