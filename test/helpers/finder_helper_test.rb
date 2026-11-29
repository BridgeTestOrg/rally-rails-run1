require "test_helper"

# Court finder rendering (AC-6.4, AC-1.1). The partials render from in-memory
# Rally::CourtRow values; no test here reads data/courts.json through the view
# or the system clock (RALLY_NOW is frozen by test_helper).
class FinderHelperTest < ActionView::TestCase
  include ContentHelper
  include ComponentsHelper
  include FinderHelper

  LA = "America/Los_Angeles".freeze
  DENVER = "America/Denver".freeze

  # Loads lib/rally/courts.rb, which also defines CourtRow.
  Rally::Courts

  def content(key) = Rally::Content.get(key)

  def row(id: "test-park", name: "Test Park", city: "Highlands Ranch", state: "CO", time_zone: DENVER,
          courts: 4, lights: true, parking: true, closed: false, status_text: "Open until 10 pm",
          closed_reason: nil, slots: [ { hhmm: "18:00", at: "2026-11-17T18:00:00-07:00" } ])
    Rally::CourtRow.new(id: id, name: name, city: city, state: state, time_zone: time_zone, courts: courts,
                        lights: lights, parking: parking, closed: closed, status_text: status_text,
                        closed_reason: closed_reason, slots: slots)
  end

  def closed_row(**overrides)
    row(id: "closed-park", name: "Closed Park", closed: true, status_text: "Closed Saturday for resurfacing",
        closed_reason: "resurfacing", slots: [], **overrides)
  end

  def filters(**values) = Rally::Filters.parse(values.transform_keys(&:to_s))

  def render_results(rows:, count:, **filter_values)
    render partial: "sections/finder/results", locals: { filters: filters(**filter_values), rows: rows, count: count }
    Nokogiri::HTML5.fragment(rendered)
  end

  def render_row(court_row)
    render partial: "sections/finder/court_row", locals: { row: court_row }
    Nokogiri::HTML5.fragment(rendered)
  end

  def render_form(**filter_values)
    render partial: "sections/finder/form", locals: { filters: filters(**filter_values) }
    Nokogiri::HTML5.fragment(rendered)
  end

  # Replaces a singleton method for the block and restores it afterwards.
  def with_singleton(object, name, replacement)
    original = object.method(name)
    object.define_singleton_method(name, &replacement)
    yield
  ensure
    object.define_singleton_method(name, original)
  end

  def with_tz(zone)
    saved = ENV.fetch("TZ", nil)
    ENV["TZ"] = zone
    yield
  ensure
    saved.nil? ? ENV.delete("TZ") : ENV["TZ"] = saved
  end

  # ---------- finder_state ----------

  test "finder_state passes the parsed filters and one clock instant to the query and keeps its result" do
    rows = [ row(id: "b"), closed_row, row(id: "a") ]
    calls = []

    with_singleton(Rally::Courts, :query, ->(f, instant) { calls << [ f, instant ]; { rows: rows, count: 2 } }) do
      state = finder_state(ActionController::Parameters.new("state" => "CA", "day" => "sat", "time" => "pm", "lights" => "1"))

      assert_equal Rally::Filters.new(state: "CA", day: "sat", time: "pm", lights: true, parking: false), state[:filters]
      assert_same rows, state[:rows]
      assert_equal [ "b", "closed-park", "a" ], state[:rows].map(&:id)
      assert_equal 2, state[:count]
    end

    assert_equal 1, calls.size
    assert_equal Rally::Filters.new(state: "CA", day: "sat", time: "pm", lights: true, parking: false), calls.first.first
    assert_equal Time.iso8601(RALLY_COMP_NOW), calls.first.last
  end

  test "finder_state falls back to the defaults for invalid, array-valued and unrelated parameters" do
    seen = []
    with_singleton(Rally::Courts, :query, ->(f, _instant) { seen << f; { rows: [], count: 0 } }) do
      finder_state(ActionController::Parameters.new("day" => "friday", "state" => "XX", "time" => %w[am pm], "lights" => "yes"))
      finder_state(ActionController::Parameters.new("email" => "a@b.co", "city" => "hoboken", "level" => "pro"))
      finder_state(ActionController::Parameters.new("state" => [ "NJ", "CO" ]))
    end

    assert_equal Rally::Filters.default.with(time: "am"), seen[0]
    assert_equal Rally::Filters.default, seen[1]
    assert_equal Rally::Filters.default.with(state: "NJ"), seen[2]
  end

  # ---------- count line, links and empty state ----------

  test "one open row reads 1 court open tomorrow" do
    html = render_results(rows: [ row ], count: 1, day: "tomorrow")

    assert_equal "1 court open tomorrow", html.at_css("[data-finder-count]").text
  end

  test "several open rows read n courts open today, in query order" do
    rows = [ row(id: "c", name: "C Park"), row(id: "a", name: "A Park"), row(id: "b", name: "B Park") ]
    html = render_results(rows: rows, count: 3)

    assert_equal "3 courts open today", html.at_css("[data-finder-count]").text
    assert_equal [ "C Park", "A Park", "B Park" ], html.css(".finder-list > li .finder-row__name").map(&:text)
    assert_nil html.at_css(".finder-empty")
  end

  test "zero open with closed rows reads No courts open on Saturday and keeps the closed rows" do
    html = render_results(rows: [ closed_row ], count: 0, day: "sat")

    assert_equal "No courts open on Saturday", html.at_css("[data-finder-count]").text
    assert_equal 1, html.css(".finder-list > li.finder-row--closed").size
    assert_nil html.at_css(".finder-empty"), "closed rows never show the empty state"
  end

  test "the clear link and local note render with rows" do
    html = render_results(rows: [ row ], count: 1)

    link = html.at_css(".finder-summary a")
    assert_equal content("finder.clear"), link.text
    assert_equal "/#courts", link["href"]
    assert_equal "_top", link["data-turbo-frame"]
    assert_equal content("finder.localNote"), html.at_css(".finder-note").text
  end

  test "an empty list shows the dashed box, two clear links and the local note" do
    html = render_results(rows: [], count: 0, state: "NJ", time: "am", lights: "1", parking: "1")

    assert_equal "No courts open today", html.at_css("[data-finder-count]").text
    assert_equal content("finder.localNote"), html.at_css(".finder-note").text
    box = html.at_css(".finder-empty")
    assert box
    assert_equal content("finder.emptyTitle"), box.at_css(".finder-empty__title").text
    assert_equal content("finder.emptyBody"), box.at_css(".finder-empty__body").text

    button = box.at_css("a.btn.btn--court")
    assert_equal content("finder.clear"), button.text.strip
    assert_equal "/#courts", button["href"]
    assert_equal "_top", button["data-turbo-frame"]

    clear_links = html.css("a").select { |a| a.text.strip == content("finder.clear") }
    assert_equal 2, clear_links.size
    assert clear_links.all? { |a| a["href"] == "/#courts" }
    assert_nil html.at_css(".finder-list")
  end

  test "the results carry the parsed filters as data" do
    html = render_results(rows: [], count: 0, state: "NJ", time: "am", lights: "1")

    data = JSON.parse(html.at_css("[data-finder-filters]")["data-finder-filters"])
    assert_equal({ "state" => "NJ", "day" => "today", "time" => "am", "lights" => true, "parking" => false }, data)
  end

  # ---------- court row ----------

  test "meta joins city, state, courts, lights and parking from content keys" do
    assert_equal "Highlands Ranch, CO · 4 courts · lights · free parking", render_row(row).at_css(".finder-row__meta").text
  end

  test "meta without lights or parking" do
    text = render_row(row(city: "Hoboken", state: "NJ", courts: 2, lights: false, parking: false)).at_css(".finder-row__meta").text
    assert_equal "Hoboken, NJ · 2 courts", text
  end

  test "meta with lights only and with parking only" do
    assert_equal "Santa Monica, CA · 2 courts · lights",
      render_row(row(city: "Santa Monica", state: "CA", courts: 2, parking: false)).at_css(".finder-row__meta").text
    assert_equal "Highlands Ranch, CO · 3 courts · free parking",
      render_row(row(courts: 3, lights: false)).at_css(".finder-row__meta").text
  end

  test "chips are in the row's own zone while the process zone is UTC" do
    slots = [ { hhmm: "17:00", at: "2026-11-17T17:00:00-08:00" }, { hhmm: "19:30", at: "2026-11-17T19:30:00-08:00" } ]

    with_tz("UTC") do
      html = render_row(row(time_zone: LA, slots: slots))

      assert_equal [ "5:00 pm", "7:30 pm" ], html.css(".finder-chip").map(&:text)
      assert_equal [ "2026-11-17T17:00:00-08:00", "2026-11-17T19:30:00-08:00" ], html.css("time.finder-chip").map { |t| t["datetime"] }
    end
  end

  test "an open row shows the status text as given and the open-count badge" do
    slots = [ { hhmm: "18:00", at: "2026-11-17T18:00:00-07:00" }, { hhmm: "20:30", at: "2026-11-17T20:30:00-07:00" } ]
    html = render_row(row(status_text: "Open until 10 pm", slots: slots))

    assert_equal "Open until 10 pm", html.at_css(".finder-row__status").text
    assert_equal "2 open", html.at_css(".badge.badge--open").text
    assert_nil html.at_css(".finder-row--closed")
  end

  test "a closed row has the Closed badge, the reason and no chips" do
    html = render_row(closed_row)

    assert html.at_css("li.finder-row.finder-row--closed")
    assert_equal content("finder.closedBadge"), html.at_css(".badge.badge--closed").text
    assert_equal "Closed Saturday for resurfacing", html.at_css(".finder-row__status").text
    assert_empty html.css(".finder-chip")
    assert_nil html.at_css(".badge--open")
  end

  # ---------- form ----------

  test "the form has three radio fieldsets and a must-have fieldset with copy legends" do
    html = render_form

    legends = html.css("fieldset > legend").map(&:text)
    assert_equal [ "State", "Day", "Time", "Must have" ], legends
    form = html.at_css("form")
    assert_equal "get", form["method"]
    assert_equal "/", form["action"]
    assert_equal content("finder.formLabel"), form["aria-label"]
    assert_equal "finder_results", form["data-turbo-frame"]
    assert_equal "replace", form["data-turbo-action"]
    assert_equal "finder-form", form["data-controller"]
    assert_includes form["data-action"], "change->finder-form#submit"
  end

  test "input names and values match the query contract and nothing else is submitted" do
    html = render_form

    assert_equal %w[all CO CA NJ], html.css("input[name=state]").map { |i| i["value"] }
    assert_equal %w[today tomorrow sat], html.css("input[name=day]").map { |i| i["value"] }
    assert_equal %w[any am pm eve], html.css("input[name=time]").map { |i| i["value"] }
    assert_equal [ "1" ], html.css("input[name=lights]").map { |i| i["value"] }
    assert_equal [ "1" ], html.css("input[name=parking]").map { |i| i["value"] }
    assert_equal %w[day lights parking state time], html.css("input[name], button[name], select[name]").map { |i| i["name"] }.uniq.sort
    assert_empty html.css("input[type=hidden]")
  end

  test "segment labels come from content keys" do
    html = render_form

    { "state" => "finder.states", "day" => "finder.days", "time" => "finder.times" }.each do |name, key|
      labels = html.css("input[name=#{name}]").map { |input| html.at_css("label[for='#{input['id']}']").text }
      assert_equal content(key).values, labels
    end
    assert_equal content("finder.lights"), html.at_css("label[for=finder-lights]").text
    assert_equal content("finder.parking"), html.at_css("label[for=finder-parking]").text
  end

  test "checked inputs follow the filters" do
    html = render_form(state: "NJ", day: "today", time: "am", lights: "1", parking: "1")

    assert_equal [ "NJ", "today", "am" ], %w[state day time].map { |n| html.at_css("input[name=#{n}][checked]")["value"] }
    assert html.at_css("input[name=lights][checked]")
    assert html.at_css("input[name=parking][checked]")

    defaults = render_form
    assert_equal [ "all", "today", "any" ], %w[state day time].map { |n| defaults.at_css("input[name=#{n}][checked]")["value"] }
    assert_nil defaults.at_css("input[name=lights][checked]")
    assert_nil defaults.at_css("input[name=parking][checked]")
  end

  test "the no-JS submit button sits in noscript with no name" do
    rendered_html = render_form.to_html

    assert_match %r{<noscript>.*Show courts.*</noscript>}m, rendered_html
    assert_no_match(/name="commit"/, rendered_html)
  end

  # ---------- section (contract C-1) ----------

  test "the section renders from POST-style params with no controller state" do
    rows = [ row(name: "Only Park"), closed_row ]
    seen = []

    with_singleton(Rally::Courts, :query, ->(f, _instant) { seen << f; { rows: rows, count: 1 } }) do
      html = Nokogiri::HTML5.fragment(ApplicationController.render(partial: "sections/finder/section"))
      assert html.at_css("section#courts[aria-labelledby=courts-heading]")
      assert_equal content("finder.heading"), html.at_css("#courts-heading").text
      assert html.at_css("form.finder-form + .finder-results > turbo-frame#finder_results")
      assert_equal "", html.at_css("[role=status][aria-live=polite][aria-atomic=true]").text
      assert_nil html.at_css("turbo-frame [role=status]"), "the live region sits outside the frame"

      controller.params = ActionController::Parameters.new("email" => "x@example.com", "city" => "hoboken", "level" => "new")
      render partial: "sections/finder/section"
      post_style = Nokogiri::HTML5.fragment(rendered)
      assert_equal "1 court open today", post_style.at_css("[data-finder-count]").text
      assert_equal [ "Only Park", "Closed Park" ], post_style.css(".finder-row__name").map(&:text)
    end

    assert_equal [ Rally::Filters.default, Rally::Filters.default ], seen
  end
end
