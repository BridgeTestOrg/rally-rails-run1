require "test_helper"

# GET /live (the live conditions frame) and the live section in GET /
# (AC-5.2, AC-5.4).
class LiveConditionsControllerTest < ActionDispatch::IntegrationTest
  include ConditionsApiHelpers

  # Loads lib/rally/conditions.rb, which also defines ConditionsEntry.
  REAL_CONDITIONS = Rally::Conditions
  INSTANT = Time.iso8601(RALLY_COMP_NOW)

  # A Rally::Conditions stand-in: returns the given entries, or raises.
  class FakeConditions
    attr_reader :instants

    def initialize(entries: nil, error: nil)
      @entries = entries
      @error = error
      @instants = []
    end

    def call(instant)
      @instants << instant
      raise @error if @error

      @entries
    end
  end

  def content(key) = Rally::Content.get(key)

  def entry(city, state, tz, available:, next_open: :default)
    next_open = { court_id: "#{city.parameterize}-park", court_name: "#{city} Park", time: Rally::Zoned.iso_with_offset(INSTANT + 3600, tz) } if next_open == :default
    Rally::ConditionsEntry.new(
      city: city, state: state, available: available, next_open: next_open,
      temp_f: (60 if available), wind_mph: (5 if available), rain_pct: (0 if available),
      verdict: ("playable" if available),
      updated_at: (Rally::Zoned.iso_with_offset(INSTANT, tz) if available),
      time_zone: tz, checked_at: Rally::Zoned.iso_with_offset(INSTANT, tz)
    )
  end

  def co(**options) = entry("Highlands Ranch", "CO", "America/Denver", **options)
  def ca(**options) = entry("Santa Monica", "CA", "America/Los_Angeles", **options)
  def nj(**options) = entry("Hoboken", "NJ", "America/New_York", **options)

  def get_live_with(fake)
    stub_const(Rally, :Conditions, fake) { get live_conditions_path }
    assert_response :ok
  end

  def card_headings = css_select(".live-card h3").map { |node| node.text.strip }

  test "GET /live returns the live_conditions frame with three cards in CO, CA, NJ order" do
    get live_conditions_path

    assert_response :ok
    assert_equal "text/html", response.media_type
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_no_match(/<html|<body/, response.body)

    assert_select "turbo-frame#live_conditions[aria-busy='false']", count: 1 do
      assert_select ".live-result[aria-busy='false']"
      assert_select ".live-card", count: 3
      assert_select ".live-notice", count: 0
      assert_select ".live-stamp", text: content("live.stampJustNow")
      assert_select ".live-stamp__dot[aria-hidden='true']", count: 1
    end
    assert_equal [ "Highlands Ranch, CO", "Santa Monica, CA", "Hoboken, NJ" ], card_headings
    assert_equal %w[CO CA NJ], css_select(".live-card").map { |node| node["data-state"] }

    { "CO" => [ "5:40 pm local time", "Breezy", %w[41° 14\ mph 10%], "Next open: Northridge Park, 6:00 pm" ],
      "CA" => [ "4:40 pm local time", "Playable", %w[66° 8\ mph 0%], "Next open: Ocean Park, 5:00 pm" ],
      "NJ" => [ "7:40 pm local time", "Not today", %w[47° 9\ mph 70%], "Next open: Pier A Park, 8:30 pm" ] }.each do |state, (time, verdict, stats, next_open)|
      assert_select ".live-card[data-state='#{state}']" do
        assert_select ".live-card__time", text: time
        assert_select ".badge", text: verdict
        assert_equal stats, css_select(".live-card[data-state='#{state}'] .live-stat__value").map { |node| node.text.strip }
        assert_equal %w[Temp Wind Rain], css_select(".live-card[data-state='#{state}'] .live-stat__label").map { |node| node.text.strip }
        assert_select ".live-card__next", text: next_open
      end
    end
  end

  test "the controller passes its one Rally::Clock.now instant to Conditions" do
    fake = FakeConditions.new(entries: [ co(available: true), ca(available: true), nj(available: true) ])
    get_live_with(fake)

    assert_equal [ INSTANT ], fake.instants
    assert_select ".live-card[data-state='CO'] .live-card__time", text: "5:40 pm local time"
  end

  test "an unexpected Conditions error returns 200 with the notice and logs only the error class" do
    io = StringIO.new
    logger = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(io)
    begin
      get_live_with(FakeConditions.new(error: RuntimeError.new("secret upstream detail ?token=abc")))
    ensure
      Rails.logger = logger
    end

    assert_select "turbo-frame#live_conditions[aria-busy='false']" do
      assert_select ".live-notice", count: 1
      assert_select ".live-notice img[alt=''][src*='conditions-unavailable']"
      assert_select ".live-notice__title", text: content("live.allUnavailableTitle")
      assert_select ".live-notice__body", text: content("live.allUnavailableBody")
      assert_select ".live-stamp", text: "National Weather Service · last checked 0 min ago"
      assert_select ".live-stamp__dot", count: 0
      assert_select ".live-card", count: 0
    end
    assert_includes io.string, "RuntimeError"
    assert_not_includes io.string, "secret upstream detail"
    assert_not_includes io.string, "token"
  end

  test "a city with no open slot keeps a card with no weather claim beside success and failure" do
    get_live_with(FakeConditions.new(entries: [ co(available: true), ca(available: false, next_open: nil), nj(available: false) ]))

    assert_select ".live-notice", count: 0
    assert_select ".live-card", count: 3
    assert_select ".live-stamp", text: content("live.stampJustNow")

    assert_select ".live-card[data-state='CA']" do
      assert_select ".live-card__none", text: content("live.noOpenSlot")
      assert_select ".badge, .live-card__stats, .live-card__down", count: 0
    end
    assert_select ".live-card[data-state='NJ']" do
      assert_select ".live-card__down", text: "Conditions unavailable for Hoboken right now."
      assert_select ".live-card__down-note", text: content("live.cityUnavailableNote")
      assert_select ".badge, .live-card__stats", count: 0
    end
    assert_select ".live-card[data-state='CO'] .badge", text: "Playable"
  end

  test "every city without an open slot shows three no-slot cards and an empty stamp" do
    get_live_with(FakeConditions.new(entries: [ co(available: false, next_open: nil), ca(available: false, next_open: nil), nj(available: false, next_open: nil) ]))

    assert_select ".live-notice", count: 0
    assert_select ".live-card .live-card__none", count: 3, text: content("live.noOpenSlot")
    assert_select ".badge, .live-card__down", count: 0
    assert_select ".live-stamp", count: 1
    assert_select ".live-stamp__text, .live-stamp__dot", count: 0
  end

  test "failed slot-bearing cities with no-slot cities show the notice" do
    get_live_with(FakeConditions.new(entries: [ co(available: false), ca(available: false, next_open: nil), nj(available: false) ]))

    assert_select ".live-notice", count: 1
    assert_select ".live-card", count: 0
    assert_select ".live-stamp", text: "National Weather Service · last checked 0 min ago"
    assert_select ".live-stamp__dot", count: 0
  end

  test "GET / holds the live heading, the eager frame and skeleton, and every lower section, with no weather call" do
    before = stub_hits
    get root_url
    after = stub_hits

    assert_response :success
    assert_equal before, after

    assert_select "section#live[aria-labelledby='live-heading']" do
      assert_select ".eyebrow", text: content("live.eyebrow")
      assert_select "h2#live-heading", text: content("live.heading")
      assert_select ".live-region[aria-live='polite'] turbo-frame#live_conditions[src='#{live_conditions_path}']" do |frames|
        assert_nil frames.first["loading"]
        assert_select ".live-result[aria-busy='true']" do
          assert_select ".live-stamp", text: content("live.stampLoading")
          assert_select ".live-stamp__dot", count: 0
          assert_select ".live-card.live-card--skeleton[aria-hidden='true']", count: 3
        end
      end
      assert_select ".live-card:not(.live-card--skeleton)", count: 0
    end
    %w[courts how waitlist faq].each { |id| assert_select "section##{id}" }
  end

  test "the live section renders without controller data, clock, weather or database work" do
    clock = Module.new { def self.now = raise("the live section read the clock") }
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" || payload[:cached] }

    html = nil
    stub_const(Rally, :Clock, clock) do
      stub_const(Rally, :Conditions, FakeConditions.new(error: RuntimeError.new("the live section called weather"))) do
        ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
          html = ApplicationController.render(partial: "sections/live/section")
        end
      end
    end

    assert_includes html, %(id="live_conditions")
    assert_includes html, ERB::Util.html_escape(content("live.stampLoading"))
    assert_empty queries
    assert_same REAL_CONDITIONS, Rally::Conditions
  end
end
