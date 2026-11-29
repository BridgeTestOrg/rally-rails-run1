require "test_helper"

# GET /api/courts at RALLY_NOW=2026-11-17T17:40:00-07:00 (set by test_helper).
class ApiCourtsTest < ActionDispatch::IntegrationTest
  KEYS = %w[id name city state timezone courts lights parking openNow status closedReason slots].freeze
  SLOT_KEYS = %w[today tomorrow sat].freeze
  FILE_ORDER = %w[northridge-park redstone-park ocean-park memorial-park pier-a-park church-square-park].freeze

  def courts(query = {})
    get "/api/courts", params: query
    assert_response :success
    assert_equal "application/json", response.media_type
    response.parsed_body
  end

  def by_id(entries)
    entries.index_by { |entry| entry["id"] }
  end

  test "six entries in file order with exactly the documented keys" do
    entries = courts

    assert_equal FILE_ORDER, entries.map { |entry| entry["id"] }
    entries.each do |entry|
      assert_equal KEYS, entry.keys, entry["id"]
      assert_equal SLOT_KEYS, entry["slots"].keys, entry["id"]
    end
  end

  test "the documented Northridge Park entry" do
    assert_equal({ "id" => "northridge-park", "name" => "Northridge Park", "city" => "Highlands Ranch", "state" => "CO",
                   "timezone" => "America/Denver", "courts" => 4, "lights" => true, "parking" => true,
                   "openNow" => true, "status" => "Open until 10 pm", "closedReason" => nil,
                   "slots" => { "today" => %w[18:00 20:30], "tomorrow" => %w[07:30 17:00], "sat" => %w[09:00 14:00] } },
                 courts.first)
  end

  test "Church Square Park is closed and every other court is open" do
    entries = by_id(courts)
    church = entries["church-square-park"]

    refute church["openNow"]
    assert_equal "Closed now · opens 7 am", church["status"]
    assert_equal [], church["slots"]["today"]
    (FILE_ORDER - [ "church-square-park" ]).each { |id| assert entries[id]["openNow"], id }
  end

  test "Redstone Park is open with no slot left today" do
    redstone = by_id(courts)["redstone-park"]

    assert redstone["openNow"]
    assert_equal "Open until 7 pm", redstone["status"]
    assert_equal [], redstone["slots"]["today"]
  end

  test "state=CA returns only Ocean Park and Memorial Park, with Memorial's Saturday closed" do
    entries = courts(state: "CA")

    assert_equal %w[ocean-park memorial-park], entries.map { |entry| entry["id"] }
    assert_equal [], entries.last["slots"]["sat"]
  end

  test "day=sat returns the same courts and keys as no day" do
    assert_equal courts, courts(day: "sat")
  end

  test "time=eve keeps all six courts with each list narrowed to 17:00 or later" do
    entries = courts(time: "eve")

    assert_equal FILE_ORDER, entries.map { |entry| entry["id"] }
    entries.each do |entry|
      entry["slots"].each_value { |list| assert list.all? { |hhmm| hhmm >= "17:00" }, entry["id"] }
    end
    assert_equal({ "today" => %w[18:00 20:30], "tomorrow" => %w[17:00], "sat" => [] }, entries.first["slots"])
  end

  test "lights and parking filter the list; invalid values fall back to defaults" do
    assert_equal %w[northridge-park memorial-park], courts(lights: "1", parking: "1").map { |entry| entry["id"] }
    assert_equal FILE_ORDER, courts(state: "TX", day: "never", time: "late", lights: "yes").map { |entry| entry["id"] }
  end

  test "the route makes no weather request" do
    before = WeatherStub.request_count
    courts

    assert_equal before, WeatherStub.request_count
  end
end
