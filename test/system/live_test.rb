require "application_system_test_case"

# Comp 04 (ok scenario): the live cards at 1280px and 390px, the layout
# metrics, and stacking at 1024px. Region screenshots go to the gitignored
# tmp/screenshots/comps/ for the visual comparison (AC-5.1).
class LiveTest < ApplicationSystemTestCase
  include PageGeometry

  VIEWPORTS = { desktop: [ 1280, 800 ], phone: [ 390, 844 ] }.freeze
  SCREENSHOT_DIR = Rails.root.join("tmp/screenshots/comps")

  CARDS = [
    [ "Highlands Ranch, CO", "5:40 pm local time", "Breezy", [ "41°", "14 mph", "10%" ], "Next open: Northridge Park, 6:00 pm" ],
    [ "Santa Monica, CA", "4:40 pm local time", "Playable", [ "66°", "8 mph", "0%" ], "Next open: Ocean Park, 5:00 pm" ],
    [ "Hoboken, NJ", "7:40 pm local time", "Not today", [ "47°", "9 mph", "70%" ], "Next open: Pier A Park, 8:30 pm" ]
  ].freeze

  BADGE_COLORS = {
    "Breezy" => [ "rgb(255, 233, 184)", "rgb(122, 75, 0)" ],
    "Playable" => [ "rgb(220, 245, 208)", "rgb(27, 94, 32)" ],
    "Not today" => [ "rgb(230, 233, 238)", "rgb(59, 66, 80)" ]
  }.freeze

  test "the three cities resolve with the comp 04 values at desktop and phone widths" do
    VIEWPORTS.each do |name, (width, height)|
      resize_viewport(width, height)
      visit "/#live"

      assert_resolved_cards
      assert_card_metrics
      assert_stamp_placement(name)
      name == :desktop ? assert_side_by_side : assert_stacked
      save_region("#{name}-04-live-conditions")
    end
  end

  test "the cards stack into one column at 1024px" do
    resize_viewport(1024, 800)
    visit "/#live"

    assert_resolved_cards
    assert_stacked
    assert_equal 1, computed_style("#live .live-grid", "grid-template-columns").split.size
  end

  private
    def assert_resolved_cards
      assert_selector "#live .live-result[aria-busy='false'] .live-card", count: 3
      assert_selector "#live .live-stamp", text: Rally::Content.get("live.stampJustNow")
      assert_selector "#live .live-stamp__dot", count: 1
      assert_no_selector "#live [aria-busy='true']"

      cards = all("#live .live-card")
      CARDS.each_with_index do |(city, time, verdict, stats, next_open), index|
        card = cards[index]
        assert_equal city, card.find("h3").text
        assert_equal time, card.find(".live-card__time").text
        assert_equal verdict, card.find(".badge").text
        assert_equal stats, card.all(".live-stat__value").map(&:text)
        assert_equal %w[Temp Wind Rain], card.all(".live-stat__label").map(&:text)
        assert_equal next_open, card.find(".live-card__next").text
      end
    end

    def assert_card_metrics
      {
        "padding-top" => "18px", "padding-left" => "18px", "border-top-width" => "1px",
        "border-top-style" => "solid", "border-top-color" => "rgb(217, 225, 218)",
        "border-top-left-radius" => "14px", "background-color" => "rgb(255, 255, 255)"
      }.each { |property, value| assert_equal value, computed_style("#live .live-card", property), property }

      assert_equal "20px", computed_style("#live .live-card__city", "font-size")
      assert_equal "600", computed_style("#live .live-card__city", "font-weight")
      assert_includes computed_style("#live .live-card__city", "font-family"), "Bricolage Grotesque"
      assert_equal "rgb(30, 107, 61)", computed_style("#live .live-card__next", "color")

      BADGE_COLORS.each do |verdict, (background, text)|
        badge = find("#live .badge", text: verdict)
        assert_equal background, badge.evaluate_script("getComputedStyle(this).backgroundColor"), verdict
        assert_equal text, badge.evaluate_script("getComputedStyle(this).color"), verdict
      end

      heights = all("#live .live-card").map { |card| card.evaluate_script("this.getBoundingClientRect().height") }
      heights.each { |height| assert_in_delta 230, height, 4 }
    end

    def assert_side_by_side
      assert_equal "16px", computed_style("#live .live-grid", "column-gap")
      boxes = card_boxes
      assert_equal 1, boxes.map { |b| b["top"].round }.uniq.size, "cards should share one row"
      boxes.each { |b| assert_in_delta 360, b["width"], 4 }
      boxes.each_cons(2) { |a, b| assert_in_delta 16, b["left"] - a["right"], 1 }
    end

    def assert_stacked
      boxes = card_boxes
      assert_equal 1, boxes.map { |b| b["left"].round }.uniq.size, "cards should share one column"
      boxes.each_cons(2) { |a, b| assert_in_delta 16, b["top"] - a["bottom"], 1 }
    end

    def assert_stamp_placement(name)
      stamp = box("#live .live-stamp")
      heading = box("#live-heading")
      grid = box("#live .live-grid")

      if name == :desktop
        assert_in_delta grid[:right], stamp[:right], 4, "stamp aligns with the grid's right edge"
        assert_operator stamp[:top], :>=, heading[:top] - 4
        assert_operator stamp[:bottom], :<=, heading[:bottom] + 4
        assert_operator stamp[:left], :>, box("#live-heading").then { |h| h[:left] + text_width("#live-heading") }, "stamp overlaps the heading"
      else
        assert_operator stamp[:top], :>=, heading[:bottom]
        assert_operator stamp[:bottom], :<=, grid[:top]
        assert_in_delta grid[:left], stamp[:left], 4
      end
    end

    def text_width(selector)
      page.evaluate_script(<<~JS)
        (function () {
          const range = document.createRange();
          range.selectNodeContents(document.querySelector(#{selector.to_json}));
          return Math.max(...[...range.getClientRects()].map(r => r.width));
        })()
      JS
    end

    def card_boxes
      page.evaluate_script(<<~JS)
        [...document.querySelectorAll("#live .live-card")].map(el => {
          const r = el.getBoundingClientRect();
          return { top: r.top, left: r.left, right: r.right, bottom: r.bottom, width: r.width };
        })
      JS
    end

    # Grows the viewport to the whole page before measuring, so the capture and
    # the measured box share one layout (viewport-relative sections above #live
    # would otherwise reflow during a beyond-viewport capture).
    def save_region(file)
      FileUtils.mkdir_p(SCREENSHOT_DIR)
      width, height = page.evaluate_script("[window.innerWidth, window.innerHeight]")
      resize_viewport(width, page.evaluate_script("document.documentElement.scrollHeight"))
      page.execute_script("window.scrollTo(0, 0)")
      region = box("#live")
      shot = page.driver.browser.execute_cdp(
        "Page.captureScreenshot",
        format: "png",
        clip: { x: 0, y: region[:top], width: page.evaluate_script("document.documentElement.clientWidth"), height: region[:height], scale: 1 }
      )
      File.binwrite(SCREENSHOT_DIR.join("#{file}.png"), Base64.decode64(shot["data"]))
    ensure
      resize_viewport(width, height) if width
    end
end
