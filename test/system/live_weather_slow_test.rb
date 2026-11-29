require "application_system_test_case"

# Comp 05 then comp 04 (AC-5.3, AC-8): each forecast takes about 2 s, so the
# page and the sections below the live region arrive first, the skeleton is
# announced as busy and its shimmer stops under reduced motion, and the swap to
# cards shifts the layout by less than 0.1. Exactly one test, on a cold cache.
class LiveWeatherSlowTest < ApplicationSystemTestCase
  include PageGeometry
  weather_scenario :weather_slow

  SCREENSHOT_DIR = Rails.root.join("tmp/screenshots/comps")

  test "the skeleton holds the place until the cards arrive without shifting the page" do
    resize_viewport(390, 844)
    visit "/#live"

    assert_selector "#live [aria-busy='true']", text: Rally::Content.get("live.stampLoading")
    assert_selector "#live .live-region[aria-live='polite'] .live-result[aria-busy='true'] .live-card--skeleton[aria-hidden='true']", count: 3
    assert_selector "#faq h2", text: Rally::Content.get("faq.heading")
    assert_selector "#waitlist h2", text: Rally::Content.get("waitlist.heading")
    save_region("phone-05-live-loading")

    assert_selector "#live .live-result[aria-busy='true']"
    assert_equal "1.4s", computed_style("#live .live-skel", "animation-duration")
    refute_equal "none", computed_style("#live .live-skel", "animation-name")
    emulate_reduced_motion
    assert_equal "none", computed_style("#live .live-skel", "animation-name")

    page.execute_script(<<~JS)
      window.__liveCls = 0;
      new PerformanceObserver(function (list) {
        for (const entry of list.getEntries()) {
          if (!entry.hadRecentInput) window.__liveCls += entry.value;
        }
      }).observe({ type: "layout-shift", buffered: true });
    JS

    assert_selector "#live .live-result[aria-busy='false'] .live-card", count: 3, wait: 5
    assert_equal [ "Highlands Ranch, CO", "Santa Monica, CA", "Hoboken, NJ" ], all("#live .live-card h3").map(&:text)
    assert_equal [ "Breezy", "Playable", "Not today" ], all("#live .live-card .badge").map(&:text)
    assert_selector "#live .live-stamp", text: Rally::Content.get("live.stampJustNow")

    cls = page.evaluate_script("window.__liveCls")
    assert_operator cls, :<, 0.1, "cumulative layout shift #{cls}"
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
