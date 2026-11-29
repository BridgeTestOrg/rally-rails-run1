require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  test "home page renders" do
    get root_url

    assert_response :success
    assert_select "h1", count: 1
    assert_select "h1", text: /#{Regexp.escape(Rally::Content.get("hero.headline"))}/
  end

  test "the server HTML always holds the default hero card" do
    get root_url

    card = Rally::Content.get("hero.card.default")
    assert_select ".hero-card [data-hero-card-target='badge']", text: card["badge"]
    assert_select ".hero-card [data-hero-card-target='name']", text: card["name"]
    assert_select ".hero-card [data-hero-card-target='line']", text: card["line"]
  end

  test "the hero card receives the time-zone map as an escaped Stimulus value" do
    get root_url

    node = css_select(".hero-card").first
    assert_equal Rally::Content.get("hero.card.byTimeZone"), JSON.parse(node["data-hero-card-by-time-zone-value"])
    assert_equal Rally::Content.get("hero.card.nearYouBadge"), node["data-hero-card-near-you-badge-value"]
  end
end
