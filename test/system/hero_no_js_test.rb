require "application_system_test_case"

class HeroNoJsTest < NoJsSystemTestCase
  test "with JavaScript off the default card shows" do
    visit root_path

    card = Rally::Content.get("hero.card.default")
    within ".hero-card" do
      assert_text card["badge"]
      assert_text card["name"]
      assert_text card["line"]
    end
    assert_no_text Rally::Content.get("hero.card.nearYouBadge")
  end
end
