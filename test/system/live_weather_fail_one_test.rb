require "application_system_test_case"

# Comp 06: Hoboken's weather fails; Highlands Ranch and Santa Monica render
# normally and Hoboken keeps a same-height unavailable card. No CLS check.
class LiveWeatherFailOneTest < ApplicationSystemTestCase
  include PageGeometry
  weather_scenario :weather_fail_one

  SCREENSHOT_DIR = Rails.root.join("tmp/screenshots/comps")

  test "the failed city gets an unavailable card the same height as its siblings" do
    { desktop: [ 1280, 800 ], phone: [ 390, 844 ] }.each do |name, (width, height)|
      resize_viewport(width, height)
      visit "/#live"

      assert_selector "#live .live-result[aria-busy='false'] .live-card", count: 3
      cards = all("#live .live-card")

      assert_equal [ "Highlands Ranch, CO", "Santa Monica, CA", "Hoboken, NJ" ], cards.map { |card| card.find("h3").text }
      assert_equal [ "Breezy", "Playable" ], cards.first(2).map { |card| card.find(".badge").text }
      cards.first(2).each { |card| assert_equal 3, card.all(".live-stat__value").size }

      hoboken = cards.last
      assert_equal "7:40 pm local time", hoboken.find(".live-card__time").text
      assert_equal "Conditions unavailable for Hoboken right now.", hoboken.find(".live-card__down").text
      assert_equal "Courts are still bookable.", hoboken.find(".live-card__down-note").text
      assert hoboken.has_no_css?(".badge")
      assert hoboken.has_no_css?(".live-stat")
      assert hoboken.has_no_css?(".live-card__next")

      heights = cards.map { |card| card.evaluate_script("this.getBoundingClientRect().height") }
      heights.each { |h| assert_in_delta heights.first, h, 0.5, "#{name}: card heights differ #{heights.inspect}" }
      assert_selector "#live .live-stamp", text: Rally::Content.get("live.stampJustNow")
      assert_no_selector "#live .live-notice"

      save_region("#{name}-06-live-one-city-unavailable")
    end
  end

  private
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
