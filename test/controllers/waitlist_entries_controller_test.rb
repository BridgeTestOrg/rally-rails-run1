require "test_helper"

# POST /waitlist (RRL-6): the Turbo Stream path (JavaScript on), the plain
# form post path (JavaScript off, Contract C-1) and privacy.
class WaitlistEntriesControllerTest < ActionDispatch::IntegrationTest
  STREAM = "text/vnd.turbo-stream.html".freeze
  INSTANT = Time.iso8601(RALLY_COMP_NOW)

  def content(key) = Rally::Content.get(key)

  def form(email: "sam@example.com", city: "highlands-ranch", level: "mid", **extra)
    { email: email, city: city, level: level }.compact.merge(extra)
  end

  def post_stream(params, session: self)
    session.post waitlist_entries_path, params: params, headers: { "Accept" => "#{STREAM}, text/html, application/xhtml+xml" }
  end

  def post_html(params, session: self)
    session.post waitlist_entries_path, params: params
  end

  def assert_no_store(target = response)
    assert_includes target.headers["Cache-Control"].to_s, "no-store"
  end

  def assert_panel_stream
    assert_equal STREAM, response.media_type
    assert_select "turbo-stream[action='update'][target='waitlist_panel']", count: 1
  end

  # The template inside the stream, as a fragment.
  def stream_fragment
    Nokogiri::HTML5.fragment(css_select("turbo-stream template").first.inner_html)
  end

  # Runs the block with WaitlistEntry.join raising an Active Record error that
  # carries an address, and returns what was logged.
  def with_failing_join
    failing = Class.new(WaitlistEntry) do
      def self.join(**)
        raise ActiveRecord::StatementInvalid, "SQLite3::BusyException for leak.me@example.com"
      end
    end
    io = StringIO.new
    saved = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(io)
    stub_const(Object, :WaitlistEntry, failing) { yield }
    io.string
  ensure
    Rails.logger = saved
  end

  # ---------- Turbo Stream (JavaScript on) ----------

  test "a valid Turbo submission updates the panel with the place and stores the row" do
    post_stream form(email: "  Sam@Example.com ")

    assert_response :ok
    assert_no_store
    assert_panel_stream
    fragment = stream_fragment
    assert_equal content("waitlist.success.badge"), fragment.at_css(".badge--success").text
    assert_equal "You're #1 for Highlands Ranch, CO.", fragment.at_css(".waitlist-result__title").text
    assert_includes fragment.at_css(".waitlist-result__body").text, "sam@example.com"
    assert_equal "#courts", fragment.at_css("a.btn.btn--court").attr("href")
    assert_equal content("waitlist.success.cta"), fragment.at_css("a.btn .btn__label").text
    assert fragment.at_css(".waitlist-result").key?("data-turbo-temporary")
    assert_nil fragment.at_css("[autofocus]")

    entry = WaitlistEntry.sole
    assert_equal [ "sam@example.com", "highlands-ranch", "mid", INSTANT ], [ entry.email, entry.city, entry.level, entry.created_at ]
  end

  test "a duplicate Turbo submission shows the stored city and its local date, not the resubmitted city" do
    post_stream form(email: "sam@example.com", city: "highlands-ranch")
    post_stream form(email: "SAM@example.com", city: "hoboken", level: "pro")

    assert_response :ok
    assert_no_store
    assert_panel_stream
    fragment = stream_fragment
    assert_equal content("waitlist.duplicate.badge"), fragment.at_css(".badge--duplicate").text
    assert_equal content("waitlist.duplicate.title"), fragment.at_css(".waitlist-result__title").text
    assert_equal "sam@example.com joined the Highlands Ranch, CO list on 17 Nov. We'll email you when your courts open.",
      fragment.at_css(".waitlist-result__body").text
    assert fragment.at_css(".waitlist-result").key?("data-turbo-temporary")
    assert_equal [ "highlands-ranch", "mid" ], WaitlistEntry.sole.slice(:city, :level).values
  end

  test "the duplicate date is formatted in the stored city's time zone" do
    # 23:30 on 17 Nov in Santa Monica is already 18 Nov in Highlands Ranch.
    stored = Time.utc(2026, 11, 18, 7, 30)
    WaitlistEntry.join(email: "pat@example.com", city: "santa-monica", level: "new", instant: stored)

    post_stream form(email: "pat@example.com", city: "highlands-ranch")

    body = stream_fragment.at_css(".waitlist-result__body").text
    assert_includes body, "Santa Monica, CA list on 17 Nov."
    assert_not_includes body, "18 Nov"
  end

  test "an invalid Turbo submission returns 422 with the input kept and each error linked" do
    post_stream form(email: "sam@", city: "highlands-ranch", level: "pro")

    assert_response :unprocessable_content
    assert_no_store
    assert_panel_stream
    fragment = stream_fragment
    email = fragment.at_css("input#waitlist-email[name='email']")
    assert_equal "sam@", email["value"]
    assert_equal "true", email["aria-invalid"]
    assert_equal "waitlist-email-error", email["aria-describedby"]
    error = fragment.at_css("#waitlist-email-error")
    assert_equal content("waitlist.errors.email"), error.text
    assert error.key?("data-turbo-temporary")
    assert_equal "highlands-ranch", fragment.at_css("select#waitlist-city option[selected]")["value"]
    assert_equal "pro", fragment.at_css("input[name='level'][checked]")["value"]
    assert_nil fragment.at_css("select#waitlist-city")["aria-invalid"]
    assert_equal 0, WaitlistEntry.count
  end

  test "an unknown city falls back to the first option and a missing level leaves every radio unchecked, both linked" do
    post_stream form(email: "sam@example.com", city: "paris", level: nil)

    assert_response :unprocessable_content
    fragment = stream_fragment
    city = fragment.at_css("select#waitlist-city")
    assert_equal WaitlistEntry::CITIES.first, city.at_css("option[selected]")["value"]
    assert_equal "true", city["aria-invalid"]
    assert_equal "waitlist-city-error", city["aria-describedby"]
    assert_equal content("waitlist.errors.city"), fragment.at_css("#waitlist-city-error").text

    radios = fragment.css("input[name='level']")
    assert_equal 3, radios.size
    assert radios.none? { |radio| radio.key?("checked") }
    assert radios.all? { |radio| radio["aria-invalid"] == "true" && radio["aria-describedby"] == "waitlist-level-error" }
    assert_equal content("waitlist.errors.level"), fragment.at_css("#waitlist-level-error").text
    assert_equal "sam@example.com", fragment.at_css("#waitlist-email")["value"]
    assert_nil fragment.at_css("#waitlist-email")["aria-invalid"]
  end

  test "a database error returns 422 with the server message, the input kept, and logs no address or message" do
    log = with_failing_join { post_stream form(email: "leak.me@example.com", city: "hoboken", level: "new") }

    assert_response :unprocessable_content
    assert_no_store
    assert_panel_stream
    fragment = stream_fragment
    assert_equal content("waitlist.errors.server"), fragment.at_css("#waitlist-server-error").text
    assert_equal "leak.me@example.com", fragment.at_css("#waitlist-email")["value"]
    assert_equal "hoboken", fragment.at_css("select#waitlist-city option[selected]")["value"]
    assert_equal "new", fragment.at_css("input[name='level'][checked]")["value"]
    assert_nil fragment.at_css("[aria-invalid]")

    assert_includes log, "ActiveRecord::StatementInvalid"
    assert_not_includes log, "leak.me"
    assert_not_includes log, "BusyException"
    assert_equal 0, WaitlistEntry.count
  end

  test "user input is escaped in the error form and in the result" do
    post_stream form(email: %(<b onclick="x">sam</b> @x.co))

    assert_response :unprocessable_content
    assert_not_includes response.body, "<b onclick"
    assert_equal %(<b onclick="x">sam</b> @x.co), stream_fragment.at_css("#waitlist-email")["value"]

    # The format allows angle brackets, so this address is stored and echoed back.
    post_stream form(email: "<i>sam</i>@x.co")

    assert_response :ok
    assert_not_includes response.body, "<i>sam</i>"
    assert_includes stream_fragment.at_css(".waitlist-result__body").text, "<i>sam</i>@x.co"
  end

  test "only the flat top-level fields are read; nested and unpermitted parameters cannot affect persistence" do
    post_stream({ email: "sam@example.com", city: "hoboken", level: "new", created_at: "2001-01-01T00:00:00Z", id: 999,
                  waitlist: { email: "other@example.com", city: "santa-monica" } })

    assert_response :ok
    entry = WaitlistEntry.sole
    assert_equal [ "sam@example.com", "hoboken", INSTANT ], [ entry.email, entry.city, entry.created_at ]
    assert_not_equal 999, entry.id

    post_stream({ waitlist: { email: "nested@example.com", city: "hoboken", level: "new" } })
    assert_response :unprocessable_content
    assert_equal 1, WaitlistEntry.count
  end

  # ---------- Plain form post (JavaScript off) ----------

  test "a valid plain post redirects 303 to /#waitlist and the followed page shows the success panel" do
    post_html form(email: "sam@example.com", city: "santa-monica", level: "new")

    assert_response :see_other
    assert_redirected_to "#{root_url}#waitlist"
    assert_no_store

    follow_redirect!
    assert_response :ok
    assert_select "#waitlist_panel[aria-live='polite'] .waitlist-result--joined" do
      assert_select ".waitlist-result__title", text: "You're #1 for Santa Monica, CA."
      assert_select ".waitlist-result__body", text: /sam@example.com/
    end
    assert_select "#waitlist_panel form", count: 0

    get root_path
    assert_select "#waitlist_panel form.waitlist-form", count: 1
    assert_select "#waitlist_panel .waitlist-result", count: 0
  end

  test "a duplicate plain post redirects and shows the already-on-the-list panel with 17 Nov" do
    post_html form(email: "sam@example.com", city: "highlands-ranch")
    follow_redirect!
    post_html form(email: "Sam@Example.com", city: "santa-monica")

    assert_response :see_other
    follow_redirect!
    assert_select ".waitlist-result--duplicate .waitlist-result__body",
      text: "sam@example.com joined the Highlands Ranch, CO list on 17 Nov. We'll email you when your courts open."
  end

  test "joint C-1: a plain post with a bad email returns 422 and the full page with every section" do
    post_html form(email: "sam@")

    assert_response :unprocessable_content
    assert_no_store
    assert_equal "text/html", response.media_type
    assert_select "header.site-header"
    assert_select "section.hero h1", text: /#{Regexp.escape(content("hero.headline"))}/
    assert_select "section#live turbo-frame#live_conditions", count: 1
    assert_select "section#courts turbo-frame#finder_results .finder-row", minimum: 1
    assert_select "section#how h2", text: content("how.heading")
    assert_select "section#faq details", count: 5
    assert_select "section#waitlist #waitlist_panel" do
      assert_select "input#waitlist-email[value='sam@'][aria-invalid='true'][aria-describedby='waitlist-email-error']"
      assert_select "#waitlist-email-error", text: content("waitlist.errors.email")
    end
    assert_equal 0, WaitlistEntry.count
  end

  test "the result is shown only to its submitter" do
    submitter = open_session
    other = open_session

    post_html form(email: "only.mine@example.com"), session: submitter
    submitter.follow_redirect!
    assert_includes submitter.response.body, "only.mine@example.com"

    other.get root_path
    assert_not_includes other.response.body, "only.mine@example.com"
    assert_equal 1, other.css_select("#waitlist_panel form.waitlist-form").size

    post_stream form(email: "only.mine@example.com"), session: other
    assert_equal content("waitlist.duplicate.title"), other.css_select("turbo-stream template").first.inner_html.then { |html| Nokogiri::HTML5.fragment(html).at_css(".waitlist-result__title").text }
    submitter.get root_path
    assert_not_includes submitter.response.body, "only.mine@example.com"
  end

  test "the idle form uses the published field names, labels and defaults" do
    get root_path

    assert_select "#waitlist form[action='#{waitlist_entries_path}'][method='post'][novalidate][data-controller='waitlist-form']" do
      assert_select "label[for='waitlist-email']", text: content("waitlist.fields.email")
      assert_select "input#waitlist-email[type='email'][name='email'][autocomplete='email'][placeholder='#{content("waitlist.fields.emailPlaceholder")}']"
      assert_select "label[for='waitlist-city']", text: content("waitlist.fields.city")
      assert_select "select#waitlist-city[name='city'] option", count: 3
      assert_select "select#waitlist-city option[selected][value='highlands-ranch']", count: 1
      assert_select "fieldset legend", text: content("waitlist.fields.level")
      assert_select "fieldset input[type='radio'][name='level']", count: 3
      assert_select "fieldset input[type='radio'][name='level'][checked][value='new']", count: 1
      assert_select "[role='status'][data-waitlist-form-target='status']", text: ""
      assert_select "button[type='submit'].btn--court .btn__label", text: content("waitlist.submit")
      assert_select ".waitlist-fine", text: content("waitlist.fine")
      assert_select "[aria-invalid]", count: 0
    end
    assert_equal %w[email city level], css_select("#waitlist form [name]").map { |node| node["name"] }.uniq - %w[authenticity_token]
  end
end
