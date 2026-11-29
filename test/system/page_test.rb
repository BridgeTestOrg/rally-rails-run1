require "application_system_test_case"

class PageTest < ApplicationSystemTestCase
  include PageGeometry

  VIEWPORTS = { desktop: [ 1280, 800 ], phone: [ 390, 844 ] }.freeze
  SCREENSHOT_DIR = Rails.root.join("tmp/screenshots/comps")

  # Comp regions captured for the visual check (AC-1.1).
  COMP_REGIONS = {
    "01-page-full" => [ "body", "body" ],
    "02-hero" => [ ".site-header", ".hero" ],
    "12-how-it-works" => [ "#how", "#how" ],
    "18-faq-and-footer" => [ "#faq", ".site-footer" ]
  }.freeze

  def content(key) = Rally::Content.get(key)

  test "page loads" do
    VIEWPORTS.each do |name, (width, height)|
      resize_viewport(width, height)
      browser_time_zone("Europe/London") do
        visit root_path

        assert_page_structure
        assert_layout_metrics(name)
        exercise_faq
        save_comp_screenshots(name)
      end
    end
  end

  private
    def assert_page_structure
      assert_title content("site.title")
      assert_selector "meta[name='description'][content='#{content("site.description")}']", visible: false
      assert_selector "meta[name='application-name'][content='#{content("site.name")}']", visible: false

      assert_selector "h1", count: 1
      assert_selector "h1", text: content("hero.headline")
      { "live" => "live", "courts" => "finder", "how" => "how", "waitlist" => "waitlist", "faq" => "faq" }.each do |id, key|
        assert_selector "section##{id} h2", text: content("#{key}.heading")
        assert_selector "section##{id} .eyebrow", text: content("#{key}.eyebrow").upcase
      end

      # The three shells render only their heading block (R-2).
      %w[live courts waitlist].each do |id|
        assert_equal [ "section-heading" ], page.evaluate_script(
          "[...document.querySelectorAll('##{id} > .container > *')].map(e => e.classList[0])"
        )
      end

      assert_selector "#faq details", count: 5
      assert_selector "#faq details[open]", count: 0

      targets = page.evaluate_script(
        "[...document.querySelectorAll('.site-header a[href^=\"#\"], .hero a[href^=\"#\"]')].map(a => a.getAttribute('href'))"
      )
      assert_includes targets, "#waitlist"
      assert_includes targets, "#live"
      targets.each { |href| assert_selector href, visible: :all }
    end

    def assert_layout_metrics(name)
      desktop = name == :desktop

      assert_equal desktop ? "72px" : "56px", computed_style("#how", "padding-top")
      assert_equal desktop ? "72px" : "56px", computed_style("#how", "padding-bottom")
      assert_equal "1160px", computed_style(".container", "max-width")
      assert_equal desktop ? "24px" : "16px", computed_style(".container", "padding-left")
      assert_equal desktop ? "24px" : "16px", computed_style(".container", "padding-right")
      assert_equal "22px", computed_style(".court", "border-top-left-radius")
      assert_equal "6px", computed_style(".court", "border-top-width")

      if desktop
        assert_in_delta 1112, box(".hero .container").then { |b| b[:width] - 48 }, 0.5
      end

      [ ".hero__actions .btn--ball", ".hero__actions .btn--ghost" ].each do |button|
        assert_in_delta 48, box(button)[:height], 0.5, "#{button} should be 48px tall"
      end
    end

    def exercise_faq
      first = find("#faq details", match: :first)
      first.find("summary").click
      assert_selector "#faq details[open]", count: 1
      assert_text content("faq.items").first["a"]

      first.find("summary").click
      assert_selector "#faq details[open]", count: 0
    end

    def save_comp_screenshots(name)
      FileUtils.mkdir_p(SCREENSHOT_DIR)

      COMP_REGIONS.each do |region, (from, to)|
        top = box(from)[:top]
        bottom = box(to)[:bottom]
        width = page.evaluate_script("document.documentElement.clientWidth")
        shot = page.driver.browser.execute_cdp(
          "Page.captureScreenshot",
          format: "png", captureBeyondViewport: true,
          clip: { x: 0, y: top, width: width, height: bottom - top, scale: 1 }
        )
        File.binwrite(SCREENSHOT_DIR.join("#{name}-#{region}.png"), Base64.decode64(shot["data"]))
      end
    end
end
