require "application_system_test_case"

# The court finder with JavaScript off (AC-6): the same URLs render the same
# server rows, and the "Show courts" button submits a plain GET to /.
class FinderNoJsTest < NoJsSystemTestCase
  URLS = [
    "/",
    "/?day=sat",
    "/?state=CO&day=tomorrow",
    "/?state=NJ&day=today&time=am&lights=1&parking=1",
    "/?day=friday&state=XX"
  ].freeze

  def expected(query)
    filters = Rally::Filters.parse(Rack::Utils.parse_nested_query(URI(query).query.to_s))
    result = Rally::Courts.query(filters, Rally::Clock.now)
    rows = result[:rows].map do |row|
      [ row.name, row.closed ? [] : row.slots.map { |slot| Rally::Format.time(Time.iso8601(slot[:at]), row.time_zone) } ]
    end
    [ rows, filters ]
  end

  def rendered_rows
    all(".finder-row").map { |row| [ row.find(".finder-row__name").text, row.all(".finder-chip").map(&:text) ] }
  end

  def assert_same_rows_as_server(url)
    rows, filters = expected(url)
    assert_equal rows, rendered_rows, url
    %i[state day time].each do |name|
      assert_selector "#courts input[name=#{name}][value='#{filters.public_send(name)}'][checked]", visible: :all
    end
  end

  test "the same URLs render the same rows as the JavaScript run" do
    URLS.each do |url|
      visit url
      assert_equal 200, page.status_code
      assert_same_rows_as_server(url)
    end

    visit "/?state=CO&day=tomorrow"
    assert_equal "2 courts open tomorrow", find("[data-finder-count]").text
    assert_equal [ [ "Northridge Park", [ "7:30 am", "5:00 pm" ] ], [ "Redstone Park", [ "8:00 am", "10:30 am", "3:00 pm" ] ] ], rendered_rows
  end

  test "Show courts submits the chosen filters as a plain GET with the matching rows" do
    visit "/"
    assert_button Rally::Content.get("finder.submitNoScript")

    within "#courts form" do
      choose "finder-state-co", allow_label_click: true
      choose "finder-day-tomorrow", allow_label_click: true
      check "finder-parking", allow_label_click: true
      click_button Rally::Content.get("finder.submitNoScript")
    end

    assert_equal "/", URI(page.current_url).path
    assert_equal "state=CO&day=tomorrow&time=any&parking=1", URI(page.current_url).query
    assert_same_rows_as_server("/?state=CO&day=tomorrow&time=any&parking=1")
    assert_selector "#finder-parking[checked]", visible: :all
  end

  test "the empty state and its clear links work without JavaScript" do
    visit "/?state=NJ&day=today&time=am&lights=1&parking=1"
    assert_selector ".finder-empty"
    assert_equal "No courts open today", find("[data-finder-count]").text

    # rack_test treats "/#courts" as a same-page fragment from "/?...", so the
    # links' destination is checked and then visited as a browser would.
    links = all("#courts a", text: Rally::Content.get("finder.clear"))
    assert_equal [ "/#courts", "/#courts" ], links.map { |link| link[:href] }
    visit links.last[:href]

    assert_equal "/", URI(page.current_url).path
    assert_equal "4 courts open today", find("[data-finder-count]").text
  end
end
