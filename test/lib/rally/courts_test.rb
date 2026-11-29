require "test_helper"

class Rally::CourtsTest < ActiveSupport::TestCase
  NOW = Time.iso8601("2026-11-17T17:40:00-07:00")
  FILE_ORDER = %w[northridge-park redstone-park ocean-park memorial-park pier-a-park church-square-park].freeze

  def document
    JSON.parse(File.read(Rally::Courts::PATH))
  end

  def filters(**values)
    Rally::Filters.parse(values)
  end

  def assert_malformed(pattern)
    doc = document
    yield doc
    error = assert_raises(Rally::Courts::MalformedData) { Rally::Courts.build(doc) }
    assert_match pattern, error.message
  end

  test "all lists the six courts in file order as frozen Rally::Court values" do
    courts = Rally::Courts.all

    assert_equal FILE_ORDER, courts.map(&:id)
    assert courts.all? { |court| court.is_a?(Rally::Court) }
    assert courts.frozen?
    assert courts.first.slots.frozen?
    assert courts.first.slots[:tue].frozen?
    assert Rally::Courts.all.find { |c| c.id == "memorial-park" }.closures.first.frozen?
  end

  test "court fields come from the file" do
    northridge = Rally::Courts.all.first

    assert_equal "America/Denver", northridge.timezone
    assert_in_delta 39.548, northridge.lat
    assert_in_delta(-104.969, northridge.lon)
    assert_equal 4, northridge.courts
    assert_equal %w[09:00 18:00 20:30], northridge.slots[:tue]
    assert_equal [ { date: "2026-11-21", reason: "resurfacing" } ],
                 Rally::Courts.all.find { |c| c.id == "memorial-park" }.closures
  end

  test "opening hours come from openingHours" do
    assert_equal({ "withLights" => { open: "07:00", close: "22:00" },
                   "withoutLights" => { open: "07:00", close: "19:00" } }, Rally::Courts.opening_hours)
  end

  test "build accepts the shipped file" do
    assert_equal FILE_ORDER, Rally::Courts.build(document)[:courts].map(&:id)
  end

  test "build rejects opening hours other than 07:00-22:00 and 07:00-19:00" do
    assert_malformed(/openingHours.withLights/) { |doc| doc["openingHours"]["withLights"]["close"] = "21:00" }
    assert_malformed(/openingHours.withoutLights/) { |doc| doc["openingHours"].delete("withoutLights") }
  end

  test "build rejects a wrong court count and duplicate ids" do
    assert_malformed(/6 courts/) { |doc| doc["courts"].pop }
    assert_malformed(/duplicate court id "northridge-park"/) { |doc| doc["courts"][1]["id"] = "northridge-park" }
  end

  test "build rejects a missing or unknown launch city" do
    assert_malformed(/no court for launch city "Hoboken"/) do |doc|
      doc["courts"][4].merge!("city" => "Santa Monica", "state" => "CA")
      doc["courts"][5].merge!("city" => "Santa Monica", "state" => "CA")
    end
    assert_malformed(/not a launch city/) { |doc| doc["courts"][0]["state"] = "CA" }
  end

  test "build rejects an unknown time zone" do
    assert_malformed(/northridge-park.timezone/) { |doc| doc["courts"][0]["timezone"] = "America/Atlantis" }
  end

  test "build rejects malformed coordinates, counts and booleans" do
    assert_malformed(/lat/) { |doc| doc["courts"][0]["lat"] = 91 }
    assert_malformed(/lon/) { |doc| doc["courts"][0]["lon"] = "west" }
    assert_malformed(/\.courts must be a positive integer/) { |doc| doc["courts"][0]["courts"] = 0 }
    assert_malformed(/lights must be true or false/) { |doc| doc["courts"][0]["lights"] = "yes" }
  end

  test "build rejects malformed slots" do
    assert_malformed(/slots must be an object/) { |doc| doc["courts"][0]["slots"].delete("sun") }
    assert_malformed(/slots.tue/) { |doc| doc["courts"][0]["slots"]["tue"] = [ "9:00" ] }
  end

  test "build rejects malformed closures" do
    assert_malformed(/closures\[0\].date/) { |doc| doc["courts"][3]["closures"][0]["date"] = "2026-02-30" }
    assert_malformed(/closures\[0\].reason/) { |doc| doc["courts"][3]["closures"][0]["reason"] = "" }
    assert_malformed(/closures must be an array/) { |doc| doc["courts"][3]["closures"] = nil }
  end

  test "build rejects a document that is not an object" do
    assert_raises(Rally::Courts::MalformedData) { Rally::Courts.build([]) }
  end

  test "query keeps a closed row with no slots and its closure reason" do
    result = Rally::Courts.query(filters(state: "CA", day: "sat"), NOW)
    memorial = result[:rows].find { |row| row.id == "memorial-park" }

    assert_kind_of Rally::CourtRow, memorial
    assert memorial.closed
    assert_equal "resurfacing", memorial.closed_reason
    assert_equal "Closed Saturday for resurfacing", memorial.status_text
    assert_equal [], memorial.slots
    assert_equal 1, result[:count]
  end

  test "query keeps a court closed now as a closed row" do
    church = Rally::Courts.query(filters(state: "NJ"), NOW)[:rows].find { |row| row.id == "church-square-park" }

    assert church.closed
    assert_nil church.closed_reason
    assert_equal [], church.slots
  end

  test "query drops an open court with no remaining slots, preserves order and counts open rows" do
    result = Rally::Courts.query(filters, NOW)

    assert_equal %w[northridge-park ocean-park memorial-park pier-a-park church-square-park], result[:rows].map(&:id)
    assert_equal 4, result[:count]
  end

  test "query narrows slots by the time bucket and drops courts left with none" do
    result = Rally::Courts.query(filters(day: "tomorrow", time: "am"), NOW)

    northridge = result[:rows].find { |row| row.id == "northridge-park" }
    assert_equal [ { hhmm: "07:30", at: "2026-11-18T07:30:00-07:00" } ], northridge.slots
    assert result[:rows].all? { |row| row.slots.all? { |slot| slot[:hhmm] < "12:00" } }
    assert_equal result[:rows].count { |row| !row.closed }, result[:count]
  end

  test "query rows carry the court's details" do
    row = Rally::Courts.query(filters, NOW)[:rows].first

    assert_equal [ "northridge-park", "Northridge Park", "Highlands Ranch", "CO", "America/Denver", 4, true, true, false, "Open until 10 pm", nil ],
                 [ row.id, row.name, row.city, row.state, row.time_zone, row.courts, row.lights, row.parking, row.closed, row.status_text, row.closed_reason ]
  end

  test "query filters by state, lights and parking" do
    assert_equal %w[northridge-park redstone-park], Rally::Courts.query(filters(state: "CO", day: "tomorrow"), NOW)[:rows].map(&:id)
    assert_equal %w[northridge-park ocean-park memorial-park pier-a-park],
                 Rally::Courts.query(filters(day: "tomorrow", lights: "1"), NOW)[:rows].map(&:id)
    assert_equal %w[northridge-park redstone-park memorial-park],
                 Rally::Courts.query(filters(day: "tomorrow", parking: "1"), NOW)[:rows].map(&:id)
  end

  test "api lists every court matching state, lights and parking, even with no slots" do
    entries = Rally::Courts.api(filters, NOW)

    assert_equal FILE_ORDER, entries.map { |entry| entry["id"] }
    redstone = entries.find { |entry| entry["id"] == "redstone-park" }
    assert redstone["openNow"]
    assert_equal [], redstone["slots"]["today"]
  end

  test "api ignores day and narrows every slots list by time" do
    assert_equal Rally::Courts.api(filters, NOW), Rally::Courts.api(filters(day: "sat"), NOW)

    Rally::Courts.api(filters(time: "eve"), NOW).each do |entry|
      entry["slots"].each_value { |list| assert list.all? { |hhmm| hhmm >= "17:00" }, entry["id"] }
    end
  end

  test "api clears only the closed day's slots" do
    memorial = Rally::Courts.api(filters(state: "CA"), NOW).find { |entry| entry["id"] == "memorial-park" }
    church = Rally::Courts.api(filters(state: "NJ"), NOW).find { |entry| entry["id"] == "church-square-park" }

    assert_equal({ "today" => [ "18:00" ], "tomorrow" => %w[07:00 12:30 19:00], "sat" => [] }, memorial["slots"])
    assert_equal({ "today" => [], "tomorrow" => %w[08:00 11:30], "sat" => [ "10:00" ] }, church["slots"])
    assert_nil memorial["closedReason"]
  end

  test "api closedReason is today's closure reason" do
    saturday = Time.iso8601("2026-11-21T10:00:00-08:00")
    memorial = Rally::Courts.api(filters(state: "CA"), saturday).find { |entry| entry["id"] == "memorial-park" }

    assert_equal "resurfacing", memorial["closedReason"]
    assert_equal "Closed Saturday for resurfacing", memorial["status"]
    refute memorial["openNow"]
    assert_equal [], memorial["slots"]["today"]
  end
end
