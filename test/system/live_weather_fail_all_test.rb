require "application_system_test_case"

# Comp 07: every city's weather fails, so the section shows one short notice
# and the last-checked stamp, and the rest of the page still renders. No CLS check.
class LiveWeatherFailAllTest < ApplicationSystemTestCase
  include PageGeometry
  weather_scenario :weather_fail_all

  SCREENSHOT_DIR = Rails.root.join("tmp/screenshots/comps")

  test "one notice replaces the cards and the lower sections survive" do
    { desktop: [ 1280, 800 ], phone: [ 390, 844 ] }.each do |name, (width, height)|
      resize_viewport(width, height)
      visit "/#live"

      assert_selector "#live .live-result[aria-busy='false'] .live-notice", count: 1
      assert_no_selector "#live .live-card"
      assert_selector "#live .live-stamp", text: "National Weather Service · last checked 0 min ago"
      assert_no_selector "#live .live-stamp__dot"

      notice = find("#live .live-notice")
      assert_equal Rally::Content.get("live.allUnavailableTitle"), notice.find(".live-notice__title").text
      assert_equal Rally::Content.get("live.allUnavailableBody"), notice.find(".live-notice__body").text
      assert_equal "700", computed_style("#live .live-notice__title", "font-weight")
      assert_equal "dashed", computed_style("#live .live-notice", "border-top-style")

      icon = notice.find("img.live-notice__icon", visible: :all)
      assert_equal "", icon[:alt]
      assert_includes icon[:src], "conditions-unavailable"
      size = icon.evaluate_script("[this.getBoundingClientRect().width, this.getBoundingClientRect().height, this.naturalWidth]")
      assert_in_delta 28, size[0], 0.5
      assert_in_delta 28, size[1], 0.5
      assert_operator size[2], :>, 0, "the icon failed to load"

      assert_operator box("#live .live-notice")[:height], :<, 200, "the notice should be the short box of comp 07"

      { "courts" => "finder", "waitlist" => "waitlist", "faq" => "faq" }.each do |id, key|
        assert_selector "section##{id} h2", text: Rally::Content.get("#{key}.heading")
      end

      save_region("#{name}-07-live-all-unavailable")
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
