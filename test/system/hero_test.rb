require "application_system_test_case"

class HeroTest < ApplicationSystemTestCase
  include PageGeometry

  def card_copy = Rally::Content.get("hero.card")

  test "Denver visitors see the Highlands Ranch near-you card at both viewports" do
    [ [ 1280, 800 ], [ 390, 844 ] ].each do |width, height|
      resize_viewport(width, height)
      browser_time_zone("America/Denver") do
        visit root_path

        assert_card "Near you", "Highlands Ranch, CO", "Northridge Park · Redstone Park"
      end
    end
  end

  test "Europe/London visitors keep the default card at both viewports" do
    [ [ 1280, 800 ], [ 390, 844 ] ].each do |width, height|
      resize_viewport(width, height)
      browser_time_zone("Europe/London") do
        visit root_path

        assert_card "3 cities", "Six public courts", "Highlands Ranch · Santa Monica · Hoboken"
      end
    end
  end

  test "Los Angeles and New York visitors see their own cities" do
    { "America/Los_Angeles" => "America/Los_Angeles", "America/New_York" => "America/New_York" }.each_key do |zone|
      entry = card_copy["byTimeZone"].fetch(zone)
      browser_time_zone(zone) do
        visit root_path

        assert_card card_copy["nearYouBadge"], entry["name"], entry["line"]
      end
    end
  end

  test "the ball and the net stay inside the drawing and above the card" do
    [ 320, 390, 1280 ].each do |width|
      resize_viewport(width, 800)
      [ "Europe/London", "America/Denver" ].each do |zone|
        browser_time_zone(zone) do
          visit root_path
          wait_for_card(zone)

          assert_court_clear("#{width}px #{zone}")
        end
      end
    end
  end

  test "the time-zone swap does not move the card or the content below it" do
    [ 320, 390, 768, 1280 ].each do |width|
      resize_viewport(width, 800)
      default_card, default_next = nil

      browser_time_zone("Europe/London") do
        visit root_path
        default_card = box(".hero-card")
        default_next = box("#live")
      end

      browser_time_zone("America/Denver") do
        visit root_path
        wait_for_card("America/Denver")

        assert_in_delta default_card[:height], box(".hero-card")[:height], 0.5, "card height changed at #{width}px"
        assert_in_delta default_card[:top], box(".hero-card")[:top], 0.5, "card moved at #{width}px"
        assert_in_delta default_next[:top], box("#live")[:top], 0.5, "content below moved at #{width}px"
      end
    end
  end

  test "enlarged card text grows the drawing instead of clipping or covering the net" do
    [ 320, 1280 ].each do |width|
      resize_viewport(width, 800)
      browser_time_zone("Europe/London") do
        visit root_path
        page.execute_script(<<~JS)
          const style = document.createElement("style");
          style.textContent = ".hero-card__name, .hero-card__line, .hero-card__badge { font-size: 26px !important; }";
          document.head.appendChild(style);
        JS

        name_clipped = page.evaluate_script(
          "[...document.querySelectorAll('.hero-card, .hero-card__text')].some(e => e.scrollHeight > e.clientHeight + 1)"
        )
        refute name_clipped, "hero card text is clipped at #{width}px"
        assert_court_clear("#{width}px enlarged")
      end
    end
  end

  test "the illustration is labelled and the card stays in the accessibility tree" do
    visit root_path

    assert_selector ".court__drawing[role='img'][aria-label='#{Rally::Content.get("hero.courtArtLabel")}']"
    assert_selector ".court__drawing .hero-card", count: 0
    assert_selector ".court > .court__lower .hero-card"
  end

  private
    def assert_card(badge, name, line)
      within ".hero-card" do
        assert_selector "[data-hero-card-target='badge']", exact_text: badge
        assert_selector "[data-hero-card-target='name']", exact_text: name
        assert_selector "[data-hero-card-target='line']", exact_text: line
      end
    end

    def wait_for_card(zone)
      expected = card_copy["byTimeZone"].dig(zone, "name") || card_copy.dig("default", "name")
      assert_selector "[data-hero-card-target='name']", exact_text: expected
    end

    def assert_court_clear(label)
      court = box(".court")
      border = 6
      inner = { top: court[:top] + border, bottom: court[:bottom] - border,
                left: court[:left] + border, right: court[:right] - border }
      card = box(".hero-card")

      { "ball" => box(".court__ball"), "net" => box(".court__net") }.each do |part, b|
        assert_operator b[:top], :>=, inner[:top] - 0.5, "#{part} above the drawing (#{label})"
        assert_operator b[:left], :>=, inner[:left] - 0.5, "#{part} left of the drawing (#{label})"
        assert_operator b[:right], :<=, inner[:right] + 0.5, "#{part} right of the drawing (#{label})"
        assert_operator b[:bottom], :<=, card[:top], "#{part} overlaps the card (#{label})"
      end
      assert_operator card[:bottom], :<=, inner[:bottom] - 15.5, "card not inset from the bottom (#{label})"
    end
end
