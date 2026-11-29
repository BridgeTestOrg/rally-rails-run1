require "test_helper"

class Rally::ContentTest < ActiveSupport::TestCase
  test "get reads a dotted path from content/rally.json" do
    assert_equal "Next open court in each city", Rally::Content.get("live.heading")
    assert_equal "Six public courts", Rally::Content.get("hero.card.default.name")
  end

  test "get returns deeply frozen values" do
    card = Rally::Content.get("hero.card")
    assert_predicate card, :frozen?
    assert_predicate card["byTimeZone"], :frozen?
    assert_predicate card["byTimeZone"]["America/Denver"]["name"], :frozen?

    steps = Rally::Content.get("how.steps")
    assert_predicate steps, :frozen?
    assert_predicate steps.first, :frozen?
    assert_raises(FrozenError) { steps.first["title"] << "!" }
  end

  test "a missing key raises KeyError naming the full key" do
    error = assert_raises(KeyError) { Rally::Content.get("live.nope.deeper") }
    assert_includes error.message, "live.nope.deeper"
  end

  test "a path through a non-hash value raises KeyError naming the full key" do
    error = assert_raises(KeyError) { Rally::Content.get("live.heading.extra") }
    assert_includes error.message, "live.heading.extra"

    error = assert_raises(KeyError) { Rally::Content.get("how.steps.0") }
    assert_includes error.message, "how.steps.0"
  end

  test "fill replaces placeholders from string or symbol keys" do
    assert_equal "Next open: Ocean Park, 5:00 pm",
      Rally::Content.fill("Next open: {court}, {time}", court: "Ocean Park", "time" => "5:00 pm")
  end

  test "fill uses to_s for present values, including nil and false" do
    assert_equal "[] [false] [3]", Rally::Content.fill("[{a}] [{b}] [{c}]", a: nil, b: false, c: 3)
  end

  test "fill leaves a placeholder with no matching key untouched" do
    assert_equal "updated {minutes} min ago", Rally::Content.fill("updated {minutes} min ago", other: 1)
  end

  test "fill makes a single pass, so filled values are not filled again" do
    assert_equal "{b} and 2", Rally::Content.fill("{a} and {b}", a: "{b}", b: 2)
  end

  test "copy_fill helper fills a content template" do
    view = ActionView::Base.empty
    view.extend(ContentHelper)

    assert_equal "Conditions unavailable for Hoboken, NJ right now.",
      view.copy_fill("live.cityUnavailable", city: "Hoboken, NJ")
    assert_equal "Main", view.copy("header.navLabel")
  end
end
