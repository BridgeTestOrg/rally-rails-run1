require "application_system_test_case"

# Court finder browser tests (AC-6, AC-6.2-6.4, AC-8). RALLY_NOW is frozen at
# the comp instant and WEATHER_URL points at the local stub (test_helper), so
# nothing here calls a real service. Comp values are asserted literally; the
# query (Rally::Courts) stays the authority for every other row.
class FinderTest < ApplicationSystemTestCase
  include PageGeometry

  SCREENSHOT_DIR = Rails.root.join("tmp/screenshots/comps")
  COMP_URLS = {
    "08-finder-today" => "/",
    "09-finder-saturday-closure" => "/?day=sat",
    "10-finder-filtered" => "/?state=CO&day=tomorrow",
    "11-finder-empty" => "/?state=NJ&day=today&time=am&lights=1&parking=1"
  }.freeze
  EMPTY_URL = COMP_URLS["11-finder-empty"]

  def content(key) = Rally::Content.get(key)

  # ---------- reading the page ----------

  def row_names = all(".finder-row__name").map(&:text)

  def row_named(name) = find(".finder-row", text: name)

  def chips(name) = row_named(name).all(".finder-chip").map(&:text)

  def count_line = find("[data-finder-count]").text

  def current_query = page.evaluate_script("window.location.search")

  def checked(name)
    page.evaluate_script("(document.querySelector('#courts input[name=#{name}]:checked') || {}).value || null")
  end

  def checkbox_checked?(name)
    page.evaluate_script("document.querySelector('#courts input[name=#{name}]').checked")
  end

  def status_text = page.evaluate_script("document.querySelector('[data-finder-status]').textContent")

  def active_id = page.evaluate_script("document.activeElement && document.activeElement.id")

  # Presses Tab from the top of the page until the element with id has focus,
  # so it is keyboard-focused (:focus-visible).
  def tab_to(id)
    page.execute_script("document.activeElement && document.activeElement.blur(); window.scrollTo(0, 0)")
    80.times do
      page.driver.browser.action.send_keys(:tab).perform
      return if active_id == id
    end
    flunk "Tab never reached ##{id}"
  end

  def label_for(name, value) = find("label[for='finder-#{name}-#{value.downcase}']")

  # The rows Rally::Courts.query gives for a query string, as [name, chips].
  def expected_rows(query)
    filters = Rally::Filters.parse(Rack::Utils.parse_nested_query(query.delete_prefix("?")))
    result = Rally::Courts.query(filters, Rally::Clock.now)
    rows = result[:rows].map do |row|
      [ row.name, row.closed ? [] : row.slots.map { |slot| Rally::Format.time(Time.iso8601(slot[:at]), row.time_zone) } ]
    end
    [ rows, result[:count], filters ]
  end

  def assert_rows_match(query)
    wait_for_results(query)
    rows, = expected_rows(query)
    assert_selector ".finder-row", count: rows.size
    assert_equal rows.map(&:first), row_names
    rows.each { |name, times| assert_equal times, chips(name), "#{name} chips for #{query}" }
  end

  def wait_for_query(query)
    assert_current_path "/#{query}"
  end

  # Waits until the rendered results carry the filters Rails parses for query
  # and no request is pending.
  def wait_for_results(query)
    _, _, filters = expected_rows(query)
    json = filters.to_h.to_json
    assert_selector "[data-finder-filters='#{json}']"
    assert_no_selector ".finder-results[aria-busy]"
  end

  def wait_for_status(text)
    40.times do
      return if status_text == text
      sleep 0.05
    end
    assert_equal text, status_text
  end

  # ---------- the comp states ----------

  test "finder from a URL" do
    visit "/?state=CO&day=tomorrow"

    assert_text "2 courts open tomorrow"
    assert_equal "2 courts open tomorrow", count_line
    assert_equal [ "Northridge Park", "Redstone Park" ], row_names
    assert_equal [ "7:30 am", "5:00 pm" ], chips("Northridge Park")
    assert_equal [ "8:00 am", "10:30 am", "3:00 pm" ], chips("Redstone Park")
    assert_equal "CO", checked("state")
    assert_equal "tomorrow", checked("day")
    assert_equal "any", checked("time")
    refute checkbox_checked?("lights")
    refute checkbox_checked?("parking")
    assert_rows_match "?state=CO&day=tomorrow"
  end

  test "Saturday shows Memorial Park as a closed row with its reason and no chips (comp 09)" do
    visit "/?day=sat"

    assert_text "5 courts open on Saturday"
    memorial = row_named("Memorial Park")
    assert_includes memorial[:class], "finder-row--closed"
    assert_equal "Closed Saturday for resurfacing", memorial.find(".finder-row__status").text
    assert_equal content("finder.closedBadge"), memorial.find(".badge--closed").text
    assert_empty memorial.all(".finder-chip")
    assert_equal "rgb(245, 247, 242)", memorial.evaluate_script("getComputedStyle(this).backgroundColor")
    assert_equal 6, all(".finder-row").size
    assert_equal "sat", checked("day")
    assert_rows_match "?day=sat"
  end

  test "the default page matches comp 08" do
    visit "/"

    assert_equal "4 courts open today", count_line
    assert_equal [ "Northridge Park", "Ocean Park", "Memorial Park", "Pier A Park", "Church Square Park" ], row_names
    assert_no_selector ".finder-row", text: "Redstone Park"

    northridge = row_named("Northridge Park")
    assert_equal "Highlands Ranch, CO · 4 courts · lights · free parking", northridge.find(".finder-row__meta").text
    assert_equal "Open until 10 pm", northridge.find(".finder-row__status").text
    assert_equal "2 open", northridge.find(".badge").text
    assert_equal [ "6:00 pm", "8:30 pm" ], chips("Northridge Park")

    ocean = row_named("Ocean Park")
    assert_equal "Santa Monica, CA · 2 courts · lights", ocean.find(".finder-row__meta").text
    assert_equal "2 open", ocean.find(".badge").text
    assert_equal [ "5:00 pm", "7:30 pm" ], chips("Ocean Park")

    assert_equal "1 open", row_named("Memorial Park").find(".badge").text
    assert_equal [ "6:00 pm" ], chips("Memorial Park")

    pier = row_named("Pier A Park")
    assert_equal "Hoboken, NJ · 3 courts · lights", pier.find(".finder-row__meta").text
    assert_equal "1 open", pier.find(".badge").text
    assert_equal [ "8:30 pm" ], chips("Pier A Park")

    church = row_named("Church Square Park")
    assert_includes church[:class], "finder-row--closed"
    assert_equal "Closed now · opens 7 am", church.find(".finder-row__status").text
    assert_equal "Closed", church.find(".badge").text
    assert_empty church.all(".finder-chip")

    link = find(".finder-summary a")
    assert_equal content("finder.clear"), link.text
    assert_equal "/#courts", link[:href].sub(%r{\Ahttps?://[^/]+}, "")
    assert_text content("finder.localNote")
    assert_no_selector ".finder-empty"
  end

  test "the comp 11 URL shows the empty state, and both clear links reset to the default results" do
    [ ".finder-summary a", ".finder-empty a.btn--court" ].each do |selector|
      visit EMPTY_URL

      assert_equal "NJ", checked("state")
      assert_equal "today", checked("day")
      assert_equal "am", checked("time")
      assert checkbox_checked?("lights")
      assert checkbox_checked?("parking")
      assert_equal "No courts open today", count_line
      assert_text content("finder.localNote")
      within ".finder-empty" do
        assert_text content("finder.emptyTitle")
        assert_text content("finder.emptyBody")
        assert_selector "a.btn.btn--court", text: content("finder.clear")
      end
      assert_equal "rgb(20, 83, 45)", computed_style(".finder-empty a.btn--court", "background-color")
      assert_equal "dashed", computed_style(".finder-empty", "border-top-style")
      assert_equal 2, all("#courts a", text: content("finder.clear")).size

      find(selector).click

      assert_current_path "/"
      assert_text "4 courts open today"
      assert_equal "all", checked("state")
      assert_equal "any", checked("time")
      refute checkbox_checked?("lights")
      refute checkbox_checked?("parking")
      assert_no_selector ".finder-empty"
    end
  end

  test "invalid values fall back to the defaults" do
    visit "/?day=friday&state=XX&time=noon&lights=yes"

    assert_equal "4 courts open today", count_line
    assert_equal "all", checked("state")
    assert_equal "today", checked("day")
    assert_equal "any", checked("time")
    refute checkbox_checked?("lights")
    assert_rows_match ""
  end

  # ---------- changing filters with JavaScript ----------

  test "a clicked radio updates the URL and rows in place, keeps focus, scroll and history length" do
    visit "/"
    assert_text "4 courts open today"
    page.execute_script("window.__finderMarker = 'kept'; window.scrollTo(0, document.querySelector('#courts').offsetTop)")
    scroll_before = page.evaluate_script("window.scrollY")
    history_before = page.evaluate_script("history.length")

    label_for("day", "sat").click

    wait_for_query "?state=all&day=sat&time=any"
    assert_text "5 courts open on Saturday"
    assert_rows_match "?day=sat"
    assert_equal "kept", page.evaluate_script("window.__finderMarker")
    assert_equal scroll_before, page.evaluate_script("window.scrollY")
    assert_equal history_before, page.evaluate_script("history.length")
    assert_equal "finder-day-sat", active_id
    wait_for_status "5 courts open on Saturday"

    label_for("state", "CO").click
    wait_for_query "?state=CO&day=sat&time=any"
    assert_rows_match "?state=CO&day=sat"
    assert_equal history_before, page.evaluate_script("history.length")
    assert_equal "finder-state-co", active_id
    wait_for_status count_line
  end

  test "keyboard arrows change a radio group and the results follow" do
    visit "/"
    assert_text "4 courts open today"
    page.execute_script("window.__finderMarker = 'kept'")

    find("#finder-time-any", visible: :all).execute_script("this.focus()")
    page.driver.browser.action.send_keys(:arrow_right).perform

    wait_for_query "?state=all&day=today&time=am"
    assert_rows_match "?time=am"
    assert_equal "finder-time-am", active_id
    assert_equal "kept", page.evaluate_script("window.__finderMarker")
    wait_for_status count_line

    page.driver.browser.action.send_keys(:arrow_right).perform
    wait_for_query "?state=all&day=today&time=pm"
    assert_equal "finder-time-pm", active_id
    assert_rows_match "?time=pm"
  end

  test "checkboxes add lights=1 and parking=1 only when checked" do
    visit "/"
    assert_text "4 courts open today"

    find("label[for=finder-lights]").click
    wait_for_query "?state=all&day=today&time=any&lights=1"
    assert_rows_match "?lights=1"
    assert_equal "finder-lights", active_id

    find("label[for=finder-parking]").click
    wait_for_query "?state=all&day=today&time=any&lights=1&parking=1"
    assert_rows_match "?lights=1&parking=1"

    find("label[for=finder-lights]").click
    wait_for_query "?state=all&day=today&time=any&parking=1"
    assert_rows_match "?parking=1"
  end

  test "an update that leaves the count unchanged is still announced" do
    visit "/"
    assert_text "4 courts open today"
    page.execute_script(<<~JS)
      window.__statusLog = [];
      new MutationObserver(() => window.__statusLog.push(document.querySelector('[data-finder-status]').textContent))
        .observe(document.querySelector('[data-finder-status]'), { childList: true, characterData: true, subtree: true });
    JS

    find("label[for=finder-lights]").click
    wait_for_query "?state=all&day=today&time=any&lights=1"
    wait_for_results "?lights=1"
    assert_equal "4 courts open today", count_line
    wait_for_status "4 courts open today"

    find("label[for=finder-lights]").click
    wait_for_query "?state=all&day=today&time=any"
    assert_selector ".finder-row", text: "Church Square Park"
    assert_equal "finder-lights", active_id

    log = nil
    assert(Array.new(40) { sleep 0.05; log = page.evaluate_script("window.__statusLog"); log.size >= 3 }.any?, "status log: #{log.inspect}")
    assert_equal [ "4 courts open today", "", "4 courts open today" ], log.reject.with_index { |text, i| i.positive? && text == log[i - 1] }.first(3)
    assert_equal "4 courts open today", status_text
  end

  test "several rapid toggles end with rows that match the final URL" do
    visit "/"
    assert_text "4 courts open today"

    %w[sat tomorrow sat today tomorrow].each { |day| label_for("day", day).click }
    label_for("state", "CO").click
    label_for("time", "pm").click

    wait_for_query "?state=CO&day=tomorrow&time=pm"
    assert_rows_match "?state=CO&day=tomorrow&time=pm"
    assert_equal "CO", checked("state")
    assert_equal "tomorrow", checked("day")
    assert_equal "pm", checked("time")
    assert_no_selector ".finder-results[aria-busy]"
  end

  # ---------- history ----------

  test "Back restores both the results and the checked controls" do
    visit "/?day=sat"
    assert_text "5 courts open on Saturday"
    visit "/?state=CO"
    assert_equal "CO", checked("state")

    go_back

    assert_text "5 courts open on Saturday"
    assert_rows_match "?day=sat"
    assert_equal "sat", checked("day")
    assert_equal "all", checked("state")
  end

  test "Back to a Turbo snapshot after in-place changes restores the applied controls" do
    visit "/?day=sat"
    assert_text "5 courts open on Saturday"
    label_for("state", "CO").click
    wait_for_query "?state=CO&day=sat&time=any"
    assert_rows_match "?state=CO&day=sat"

    find(".finder-summary a").click
    assert_current_path "/"
    assert_text "4 courts open today"
    assert_equal "all", checked("state")

    go_back

    wait_for_query "?state=CO&day=sat&time=any"
    assert_rows_match "?state=CO&day=sat"
    assert_equal "CO", checked("state")
    assert_equal "sat", checked("day")
    assert_no_selector ".finder-results[aria-busy]"
  end

  test "Back restores the server-normalized controls for invalid, array and repeated keys" do
    {
      "/?day=friday&state=XX" => { "state" => "all", "day" => "today", query: "" },
      "/?state[]=NJ&state[]=CO" => { "state" => "NJ", "day" => "today", query: "?state=NJ" },
      "/?state=CO&state=NJ&day=sat" => { "state" => "NJ", "day" => "sat", query: "?state=NJ&day=sat" }
    }.each do |url, expected|
      visit url
      visit "/?state=CA&day=tomorrow"
      assert_equal "CA", checked("state")

      go_back

      assert_rows_match expected[:query]
      assert_equal expected["state"], checked("state"), url
      assert_equal expected["day"], checked("day"), url
    end
  end

  # ---------- failures and superseded requests ----------

  FETCH_HARNESS = <<~JS.freeze
    (function () {
      if (window.__finderFetch) return;
      const original = window.fetch.bind(window);
      const h = window.__finderFetch = { mode: null, held: [], ends: 0 };
      document.addEventListener("turbo:submit-end", () => { h.ends += 1; });
      window.fetch = function (url, options) {
        const frame = new Headers((options && options.headers) || {}).get("Turbo-Frame");
        if (frame !== "finder_results" || !h.mode) return original(url, options);
        const mode = h.mode;
        if (mode === "error500") {
          return Promise.resolve(new Response("<html><body><p>No courts open today</p></body></html>",
            { status: 500, headers: { "Content-Type": "text/html; charset=utf-8" } }));
        }
        if (mode === "missing") {
          return Promise.resolve(new Response("<html><head></head><body><p>No courts open today</p></body></html>",
            { status: 200, headers: { "Content-Type": "text/html; charset=utf-8" } }));
        }
        if (mode === "hold" || mode === "hold-ignoring-abort") {
          h.mode = null;
          return new Promise((resolve, reject) => {
            const entry = { url: String(url), release: () => original(url, mode === "hold" ? options : { ...options, signal: undefined }).then(resolve, reject) };
            if (mode === "hold" && options && options.signal) {
              options.signal.addEventListener("abort", () => { entry.aborted = true; reject(new DOMException("aborted", "AbortError")); });
            }
            h.held.push(entry);
          });
        }
        return original(url, options);
      };
    })()
  JS

  def install_fetch_harness = page.execute_script(FETCH_HARNESS)

  def fetch_mode(mode) = page.execute_script("window.__finderFetch.mode = #{mode.to_json}")

  def submit_ends = page.evaluate_script("window.__finderFetch.ends")

  def wait_until(message = "condition")
    40.times do
      return if yield
      sleep 0.05
    end
    flunk "timed out waiting for #{message}"
  end

  %w[error500 missing].each do |mode|
    test "a #{mode} response keeps the last rows and URL and restores the controls" do
      visit "/?day=sat"
      assert_text "5 courts open on Saturday"
      install_fetch_harness
      fetch_mode(mode)
      ends = submit_ends

      label_for("state", "NJ").click

      wait_until("the failed submission to end") { submit_ends > ends }
      wait_until("the controls to revert") { checked("state") == "all" }
      assert_equal "sat", checked("day")
      assert_current_path "/?day=sat"
      assert_equal "5 courts open on Saturday", count_line
      assert_rows_match "?day=sat"
      assert_no_selector ".finder-results[aria-busy]"
      assert_no_selector ".finder-empty"
      assert_no_text "Content missing"
      assert_equal "", status_text
      assert_equal "finder-state-nj", active_id

      fetch_mode(nil)
      label_for("state", "CO").click
      wait_for_query "?state=CO&day=sat&time=any"
      assert_rows_match "?state=CO&day=sat"
      wait_for_status count_line
    end
  end

  test "a held request shows busy and a superseding change wins without a rollback" do
    visit "/"
    assert_text "4 courts open today"
    install_fetch_harness
    fetch_mode("hold")

    label_for("day", "sat").click
    assert_selector ".finder-results[aria-busy='true']"
    assert_equal "4 courts open today", count_line, "rows stay readable while busy"

    label_for("state", "CO").click

    wait_for_query "?state=CO&day=sat&time=any"
    assert_rows_match "?state=CO&day=sat"
    assert_equal "CO", checked("state")
    assert_equal "sat", checked("day")
    assert_no_selector ".finder-results[aria-busy]"
    wait_for_status count_line
    assert page.evaluate_script("window.__finderFetch.held[0].aborted")
  end

  test "a superseded request that completes late changes nothing" do
    visit "/"
    assert_text "4 courts open today"
    install_fetch_harness
    fetch_mode("hold-ignoring-abort")

    label_for("day", "sat").click
    assert_selector ".finder-results[aria-busy='true']"
    label_for("state", "NJ").click

    wait_for_query "?state=NJ&day=sat&time=any"
    wait_for_results "?state=NJ&day=sat"
    assert_rows_match "?state=NJ&day=sat"
    wait_for_status count_line
    final_status = status_text
    ends = submit_ends

    page.execute_script("window.__finderFetch.held[0].release()")
    wait_until("the late submission to end") { submit_ends > ends }
    sleep 0.2

    assert_current_path "/?state=NJ&day=sat&time=any"
    assert_rows_match "?state=NJ&day=sat"
    assert_equal "NJ", checked("state")
    assert_equal "sat", checked("day")
    assert_equal final_status, status_text
    assert_no_selector ".finder-results[aria-busy]"
  end

  # ---------- accessibility and layout ----------

  test "every control has an accessible name and group label, a 44px target and a visible focus ring" do
    visit "/"

    controls = page.evaluate_script(<<~JS)
      [...document.querySelectorAll('#courts input')].map(function (input) {
        const label = input.labels[0];
        const fieldset = input.closest('fieldset');
        const legendId = fieldset.getAttribute('aria-labelledby');
        const legend = legendId ? document.getElementById(legendId) : fieldset.querySelector('legend');
        const target = input.type === 'radio' ? label : input.closest('.finder-check');
        return { name: input.name, label: label && label.textContent.trim(), group: legend && legend.textContent.trim(),
                 height: target.getBoundingClientRect().height, inputHeight: input.getBoundingClientRect().height,
                 type: input.type };
      })
    JS

    assert_equal 13, controls.size
    controls.each do |control|
      assert control["label"].present?, "#{control["name"]} has no label"
      assert control["group"].present?, "#{control["name"]} has no group label"
      assert_operator control["height"], :>=, 44, "#{control["label"]} target is shorter than 44px"
      assert_operator control["inputHeight"], :>=, 44, "#{control["label"]} checkbox is shorter than 44px" if control["type"] == "checkbox"
    end
    assert_equal [ "State", "Day", "Time", "Must have" ], page.evaluate_script("[...document.querySelectorAll('#courts legend')].map(l => l.textContent.trim())")

    tab_to("finder-day-today")
    ring = page.evaluate_script(<<~JS)
      (function () { const s = getComputedStyle(document.querySelector("label[for='finder-day-today']"));
        return [s.outlineStyle, s.outlineWidth, s.outlineColor, s.outlineOffset]; })()
    JS
    assert_equal [ "solid", "3px", "rgb(37, 99, 235)", "2px" ], ring

    tab_to("finder-lights")
    assert_equal "solid", computed_style("#finder-lights", "outline-style")
    assert_equal "3px", computed_style("#finder-lights", "outline-width")
  end

  test "segment labels never break mid-word and nothing scrolls sideways from 320px to 1280px" do
    [ 320, 390, 520, 768, 1024, 1280 ].each do |width|
      resize_viewport(width, 900)
      visit EMPTY_URL.sub("lights=1&parking=1", "")

      scroll_width, inner_width = page_overflow
      assert_operator scroll_width, :<=, inner_width, "page scrolls sideways at #{width}px"
      multi_line = page.evaluate_script(<<~JS)
        [...document.querySelectorAll('.finder-segment, .finder-chip')].filter(function (el) {
          const range = document.createRange(); range.selectNodeContents(el);
          return new Set([...range.getClientRects()].map(r => Math.round(r.top))).size > 1;
        }).map(el => el.textContent)
      JS
      assert_empty multi_line, "labels wrapped mid-label at #{width}px"
      overflowing = page.evaluate_script(<<~JS)
        [...document.querySelectorAll('#courts *')].filter(function (el) {
          const r = el.getBoundingClientRect(); return r.right > document.documentElement.clientWidth + 0.5;
        }).map(el => el.className)
      JS
      assert_empty overflowing, "finder elements overflow at #{width}px"
    end
  end

  test "measured layout at 1280px and 390px" do
    resize_viewport(1280, 900)
    visit "/"

    assert_in_delta 360, box(".finder-form")[:width], 0.5
    assert_equal "rgb(245, 247, 242)", computed_style(".finder-form", "background-color")
    assert_equal "14px", computed_style(".finder-form", "border-top-left-radius")
    assert_equal "20px", computed_style(".finder-form", "padding-top")
    assert_in_delta 28, box(".finder-results")[:left] - box(".finder-form")[:right], 0.5
    container = box("#courts > .container")
    assert_in_delta container[:left] + 24, box(".finder-form")[:left], 0.5
    assert_in_delta container[:right] - 24, box(".finder-results")[:right], 0.5

    assert_equal "18px", computed_style(".finder-row", "padding-left")
    assert_equal "18px", computed_style(".finder-row", "padding-right")
    assert_in_delta 18, computed_style(".finder-row", "padding-top").to_f, 4, "row padding within the 4px tolerance"
    assert_equal "14px", computed_style(".finder-row", "border-top-left-radius")
    assert_equal "1px", computed_style(".finder-row", "border-top-width")
    assert_equal "rgb(217, 225, 218)", computed_style(".finder-row", "border-top-color")
    assert_equal "10px", computed_style(".finder-chip", "border-top-left-radius")
    rows = all(".finder-row").map { |row| row.evaluate_script("this.getBoundingClientRect().top + this.offsetHeight") }
    tops = all(".finder-row").map { |row| row.evaluate_script("this.getBoundingClientRect().top") }
    assert_in_delta 12, tops[1] - rows[0], 0.5
    assert_equal "rgb(20, 83, 45)", computed_style("label[for=finder-state-all]", "background-color")
    assert_operator box(".finder-row .badge")[:right], :>, box(".finder-row__meta")[:right]

    resize_viewport(1024, 900)
    visit "/"
    assert_operator box(".finder-results")[:top], :>=, box(".finder-form")[:bottom], "stacks at 1024px"

    resize_viewport(390, 900)
    visit "/"
    assert_operator box(".finder-results")[:top], :>=, box(".finder-form")[:bottom]
    container = box("#courts > .container")
    assert_in_delta container[:left] + 16, box(".finder-form")[:left], 0.5
    assert_in_delta container[:width] - 32, box(".finder-form")[:width], 0.5
    assert_equal "14px", computed_style(".finder-form", "padding-top")
  end

  test "finder-region screenshots for comps 08 to 11 at 1280px and 390px" do
    FileUtils.mkdir_p(SCREENSHOT_DIR)

    { desktop: [ 1280, 900 ], phone: [ 390, 900 ] }.each do |name, (width, height)|
      resize_viewport(width, height)
      COMP_URLS.each do |comp, url|
        visit url
        assert_selector "[data-finder-count]"
        region = box("#courts")
        shot = page.driver.browser.execute_cdp(
          "Page.captureScreenshot",
          format: "png", captureBeyondViewport: true,
          clip: { x: 0, y: region[:top], width: page.evaluate_script("document.documentElement.clientWidth"), height: region[:height], scale: 1 }
        )
        path = SCREENSHOT_DIR.join("#{name}-#{comp}.png")
        File.binwrite(path, Base64.decode64(shot["data"]))
        assert_operator File.size(path), :>, 0
      end
    end
  end
end
