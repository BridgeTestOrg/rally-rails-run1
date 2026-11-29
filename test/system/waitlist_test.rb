require "application_system_test_case"

# Waitlist browser tests (RRL-6: AC-7, AC-7.4, AC-8). RALLY_NOW is frozen at
# the comp instant and WEATHER_URL points at the local stub (test_helper), so
# nothing here calls a real service. The console-error check is inherited;
# the expected 422 resource line of a field-error response is drained
# explicitly where a test causes one.
class WaitlistTest < ApplicationSystemTestCase
  include PageGeometry

  SCREENSHOT_DIR = Rails.root.join("tmp/screenshots/comps")

  # Wraps fetch for POST /waitlist only: counts requests and can hold one,
  # fail it at the network level, or answer with a non-stream error page.
  FETCH_HARNESS = <<~JS.freeze
    (function () {
      if (window.__waitlistFetch) return;
      const original = window.fetch.bind(window);
      const h = window.__waitlistFetch = { mode: null, held: [], posts: 0, ends: 0 };
      document.addEventListener("turbo:submit-end", () => { h.ends += 1; });
      window.fetch = function (url, options) {
        const method = ((options && options.method) || "GET").toUpperCase();
        const path = new URL(String(url), location.href).pathname;
        if (method !== "POST" || path !== "/waitlist") return original(url, options);
        h.posts += 1;
        const mode = h.mode;
        if (mode === "hold") {
          return new Promise((resolve, reject) => {
            h.held.push({ release: () => original(url, options).then(resolve, reject) });
          });
        }
        if (mode === "network") {
          return Promise.reject(new TypeError("Failed to fetch"));
        }
        if (mode === "html500") {
          return Promise.resolve(new Response("<html><body><p>Internal error</p></body></html>",
            { status: 500, headers: { "Content-Type": "text/html; charset=utf-8" } }));
        }
        return original(url, options);
      };
    })()
  JS

  def content(key) = Rally::Content.get(key)

  def install_fetch_harness = page.execute_script(FETCH_HARNESS)
  def fetch_mode(mode) = page.execute_script("window.__waitlistFetch.mode = #{mode.to_json}")
  def posts = page.evaluate_script("window.__waitlistFetch.posts")
  def submit_ends = page.evaluate_script("window.__waitlistFetch.ends")

  def wait_until(message = "condition")
    80.times do
      return if yield
      sleep 0.05
    end
    flunk "timed out waiting for #{message}"
  end

  def status_text = page.evaluate_script("document.querySelector('#waitlist [role=status]').textContent")

  def visit_waitlist
    visit "/"
    assert_selector "#waitlist form.waitlist-form"
    find("#waitlist").scroll_to(:center)
  end

  def fill_waitlist(email:, city: nil, level: nil)
    within "#waitlist" do
      fill_in content("waitlist.fields.email"), with: email
      select content("waitlist.cities.#{city}"), from: content("waitlist.fields.city") if city
      find("label", text: content("waitlist.levels.#{level}"), exact_text: true).click if level
    end
  end

  def submit_waitlist = find("#waitlist button[type=submit]").click

  # A field-error response is a 422, which Chrome logs as a failed resource.
  # Drain exactly those lines; anything else still fails the test.
  def drain_expected_422_lines
    unexpected = collect_console_errors.reject { |entry| entry.message.match?(%r{/waitlist - Failed to load resource: .*422}) }
    assert_empty unexpected.map(&:message)
  end

  def drain_expected_failure_lines
    unexpected = collect_console_errors.reject do |entry|
      entry.message.match?(%r{/waitlist - Failed to load resource|Failed to fetch|Internal error|500})
    end
    assert_empty unexpected.map(&:message)
  end

  # ---------- comps 14, 17, 16 ----------

  test "a bad email shows the error under the field, keeps the input and links them (comp 14)" do
    visit_waitlist
    fill_waitlist(email: "sam@")
    submit_waitlist

    assert_selector "#waitlist-email-error", text: content("waitlist.errors.email")
    email = find_field(content("waitlist.fields.email"))
    assert_equal "sam@", email.value
    assert_equal "true", email["aria-invalid"]
    assert_equal "waitlist-email-error", email["aria-describedby"]
    assert_equal "highlands-ranch", find_field(content("waitlist.fields.city")).value
    assert find("#waitlist-level-new", visible: :all).checked?
    assert_selector "#waitlist_panel[aria-live='polite']"
    assert_equal "", status_text
    assert_no_selector ".waitlist-status--visible"
    assert_equal 0, WaitlistEntry.count
    drain_expected_422_lines
  end

  test "a valid sign-up shows the place for the city and Browse courts (comp 17), then a duplicate shows the join date (comp 16)" do
    visit_waitlist
    fill_waitlist(email: "sam@example.com", city: "highlands-ranch", level: "mid")
    submit_waitlist

    within "#waitlist_panel" do
      assert_selector ".badge", text: content("waitlist.success.badge")
      assert_selector "h3", text: "You're #1 for Highlands Ranch, CO."
      assert_text "We'll email sam@example.com when your courts open."
      assert_equal "#courts", find_link(content("waitlist.success.cta"))["href"].then { |href| URI(href).fragment.then { |f| "##{f}" } }
    end
    assert_no_selector "#waitlist form"
    assert_equal [ "sam@example.com", "highlands-ranch", "mid" ], WaitlistEntry.sole.slice(:email, :city, :level).values
    assert_not_equal "waitlist-email", page.evaluate_script("document.activeElement && document.activeElement.id")

    visit_waitlist
    fill_waitlist(email: "Sam@Example.com", city: "hoboken", level: "pro")
    submit_waitlist

    within "#waitlist_panel" do
      assert_selector ".badge", text: content("waitlist.duplicate.badge")
      assert_selector "h3", text: content("waitlist.duplicate.title")
      assert_text "sam@example.com joined the Highlands Ranch, CO list on 17 Nov."
    end
    assert_equal 1, WaitlistEntry.count
  end

  test "keyboard: Enter in the email field submits, and the result works on a phone" do
    resize_viewport(390, 844)
    visit_waitlist
    fill_waitlist(email: "kim@example.com", city: "santa-monica")
    find_field(content("waitlist.fields.email")).send_keys(:enter)

    assert_selector "#waitlist_panel h3", text: "You're #1 for Santa Monica, CA."
    width, inner = page_overflow
    assert_operator width, :<=, inner
  end

  # ---------- comp 15: Joining… and double submit ----------

  test "while the request is held the button is busy and disabled, the status says Joining…, and a second press does nothing" do
    visit_waitlist
    install_fetch_harness
    fetch_mode("hold")
    fill_waitlist(email: "sam@example.com", city: "highlands-ranch", level: "mid")
    submit_waitlist

    button = find("#waitlist button[type=submit]")
    wait_until("the busy state") { button["aria-busy"] == "true" }
    assert button.disabled?
    assert_equal content("waitlist.submitting"), button.find(".btn__label").text
    assert_equal content("waitlist.submitting"), status_text
    assert_equal "rally-spin", computed_style("#waitlist .btn__spinner", "animation-name")
    assert_not_equal "none", computed_style("#waitlist .btn__spinner", "display")

    page.execute_script("document.querySelector('#waitlist button[type=submit]').click()")
    page.execute_script("document.querySelector('#waitlist form').requestSubmit()")
    find_field(content("waitlist.fields.email")).send_keys(:enter)
    sleep 0.2
    assert_equal 1, posts

    page.execute_script("window.__waitlistFetch.held[0].release()")
    assert_selector "#waitlist_panel h3", text: "You're #1 for Highlands Ranch, CO."
    assert_equal 1, posts
    assert_equal 1, WaitlistEntry.count
  end

  test "under reduced motion the busy spinner does not animate" do
    emulate_reduced_motion
    visit_waitlist
    install_fetch_harness
    fetch_mode("hold")
    fill_waitlist(email: "sam@example.com")
    submit_waitlist

    wait_until("the busy state") { find("#waitlist button[type=submit]")["aria-busy"] == "true" }
    assert_equal "none", computed_style("#waitlist .btn__spinner", "animation-name")

    page.execute_script("window.__waitlistFetch.held[0].release()")
    assert_selector "#waitlist_panel h3", text: "You're #1"
  end

  # ---------- failures with no usable stream ----------

  { "network" => "a network error", "html500" => "a non-stream error page" }.each do |mode, label|
    test "#{label} keeps the inputs, restores the button and shows the server error visibly, without retrying" do
      visit_waitlist
      install_fetch_harness
      fetch_mode(mode)
      fill_waitlist(email: "sam@example.com", city: "hoboken", level: "pro")
      ends = submit_ends
      submit_waitlist

      wait_until("the submission to end") { submit_ends > ends }
      assert_selector "#waitlist [role=status].waitlist-status--visible", text: content("waitlist.errors.server")
      assert_equal "sam@example.com", find_field(content("waitlist.fields.email")).value
      assert_equal "hoboken", find_field(content("waitlist.fields.city")).value
      assert find("#waitlist-level-pro", visible: :all).checked?

      button = find("#waitlist button[type=submit]")
      assert_not button.disabled?
      assert_nil button["aria-busy"]
      assert_equal content("waitlist.submit"), button.find(".btn__label").text
      assert_no_text "Internal error"
      assert_current_path "/"
      sleep 0.3
      assert_equal 1, posts
      assert_equal 0, WaitlistEntry.count
      drain_expected_failure_lines

      fetch_mode(nil)
      submit_waitlist
      assert_selector "#waitlist_panel h3", text: "You're #1 for Hoboken, NJ."
    end
  end

  # ---------- snapshots ----------

  test "a Turbo snapshot does not restore a submitted address" do
    visit_waitlist
    fill_waitlist(email: "private.person@")
    submit_waitlist
    assert_selector "#waitlist-email-error"
    drain_expected_422_lines

    page.execute_script("Turbo.visit('/?day=tomorrow')")
    assert_current_path "/?day=tomorrow"
    go_back
    assert_current_path "/"

    assert_selector "#waitlist form.waitlist-form"
    assert_no_selector "#waitlist-email-error"
    assert_equal "", find_field(content("waitlist.fields.email")).value
    assert_not_includes page.html, "private.person"
  end

  # ---------- sizes, layout and comp screenshots ----------

  test "labelled controls are at least 44px tall and the button 48px, at 1280px and 390px" do
    [ [ 1280, 800 ], [ 390, 844 ], [ 320, 700 ] ].each do |width, height|
      resize_viewport(width, height)
      visit_waitlist

      %w[#waitlist-email #waitlist-city].each do |selector|
        assert_operator box(selector)[:height], :>=, 44, "#{selector} at #{width}px"
      end
      WaitlistEntry::LEVELS.each do |level|
        assert_operator box("label[for='waitlist-level-#{level}']")[:height], :>=, 44, "#{level} at #{width}px"
      end
      assert_operator box("#waitlist button[type=submit]")[:height], :>=, 48, "button at #{width}px"

      overflow, inner = page_overflow
      assert_operator overflow, :<=, inner, "no sideways scroll at #{width}px"
    end
  end

  test "measured values: 28px card padding, 20px between fields, 10px input radius, 48px button" do
    resize_viewport(1280, 800)
    visit_waitlist

    assert_equal "28px", computed_style(".waitlist-card", "padding-top")
    assert_equal "28px", computed_style(".waitlist-card", "padding-left")
    assert_equal "rgb(255, 255, 255)", computed_style(".waitlist-card", "background-color")
    assert_equal "20px", computed_style(".waitlist-form", "row-gap")
    assert_equal "10px", computed_style("#waitlist-email", "border-top-left-radius")
    assert_equal "10px", computed_style("#waitlist-city", "border-top-left-radius")
    assert_in_delta 48, box("#waitlist button[type=submit]")[:height], 0.5
    assert_equal "rgb(20, 83, 45)", computed_style("label[for='waitlist-level-new']", "background-color")

    # Comp 13 at a 1280px layout width: the card spans 611px to 1196px. A
    # classic scrollbar narrows the layout, so measure from the centred
    # 1160px content box.
    card = box(".waitlist-card")
    content_left = (page.evaluate_script("document.documentElement.clientWidth") - 1160) / 2.0
    assert_in_delta content_left + 551, card[:left], 4
    assert_in_delta 585, card[:width], 4
    assert_in_delta box("#waitlist .eyebrow")[:top], card[:top], 4

    resize_viewport(390, 844)
    visit_waitlist
    assert_operator box(".waitlist-card")[:top], :>, box(".waitlist-perks")[:bottom], "the card stacks under the copy"
    assert_in_delta 16, box(".waitlist-card")[:left], 0.5
  end

  test "waitlist-region screenshots for comps 13 to 17 and the region in 01, at 1280px and 390px" do
    FileUtils.mkdir_p(SCREENSHOT_DIR)

    { desktop: [ 1280, 800 ], phone: [ 390, 1100 ] }.each do |name, (width, height)|
      resize_viewport(width, height)
      WaitlistEntry.delete_all

      visit_waitlist
      save_region("#{name}-13-waitlist")
      save_region("#{name}-01-page-full-waitlist")

      fill_waitlist(email: "sam@example")
      submit_waitlist
      assert_selector "#waitlist-email-error"
      drain_expected_422_lines
      save_region("#{name}-14-waitlist-error")

      visit_waitlist
      install_fetch_harness
      fetch_mode("hold")
      fill_waitlist(email: "sam@example.com")
      submit_waitlist
      wait_until("the busy state") { find("#waitlist button[type=submit]")["aria-busy"] == "true" }
      save_region("#{name}-15-waitlist-joining")
      page.execute_script("window.__waitlistFetch.held[0].release()")
      assert_selector ".waitlist-result--joined"
      save_region("#{name}-17-waitlist-success")

      visit_waitlist
      fill_waitlist(email: "sam@example.com")
      submit_waitlist
      assert_selector ".waitlist-result--duplicate"
      save_region("#{name}-16-waitlist-already-on-list")
    end
  end

  private
    # Selenium's element screenshot scrolls the region into view itself.
    def save_region(file)
      path = SCREENSHOT_DIR.join("#{file}.png")
      find("#waitlist").native.save_screenshot(path.to_s)
      assert_operator File.size(path), :>, 0
    end
end
