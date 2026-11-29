require "test_helper"

class ComponentsHelperTest < ActionView::TestCase
  BADGES = {
    "playable" => "green", "open" => "green", "success" => "green",
    "breezy" => "amber", "duplicate" => "amber",
    "not_today" => "grey", "closed" => "grey"
  }.freeze

  test "rally_badge renders every variant as a pill with its color family" do
    BADGES.each do |variant, tone|
      render html: rally_badge(variant, "Label")

      assert_select "span.badge.badge--#{tone}", text: "Label", count: 1
    end
  end

  test "rally_badge maps not_today with an underscore, matching the API" do
    render html: rally_badge(:not_today, Rally::Content.get("live.verdicts.notToday"))
    assert_select "span.badge.badge--grey.badge--not-today", text: "Not today"
  end

  test "rally_badge escapes its text and rejects unknown variants" do
    render html: rally_badge("open", "<b>2 open</b>")
    assert_select "span.badge b", count: 0
    assert_includes rendered, "&lt;b&gt;2 open&lt;/b&gt;"

    assert_raises(ArgumentError) { rally_badge("purple", "x") }
  end

  test "rally_button renders each variant as a link when given an href" do
    %w[ball ghost court].each do |variant|
      render html: rally_button("Go", variant: variant, href: "#waitlist")

      assert_select "a.btn.btn--#{variant}[href='#waitlist']", count: 1 do
        assert_select "span.btn__spinner[aria-hidden='true']", count: 1
        assert_select "span.btn__label", text: "Go"
      end
      assert_select "a[aria-busy]", count: 0
    end
  end

  test "rally_button renders each variant as a native button without an href" do
    %w[ball ghost court].each do |variant|
      render html: rally_button("Send", variant: variant)

      assert_select "button.btn.btn--#{variant}[type='button']:not([disabled])", count: 1 do
        assert_select "span.btn__spinner[aria-hidden='true']", count: 1
        assert_select "span.btn__label", text: "Send"
      end
    end

    render html: rally_button("Send", variant: "court", type: "submit")
    assert_select "button[type='submit']"
  end

  test "a loading button is busy and disabled" do
    render html: rally_button("Joining", variant: "court", type: "submit", loading: true)
    assert_select "button[aria-busy='true'][disabled]", count: 1
  end

  test "a loading link is busy, aria-disabled and out of the tab order" do
    render html: rally_button("Joining", variant: "ball", href: "#waitlist", loading: true)
    assert_select "a[aria-busy='true'][aria-disabled='true'][tabindex='-1']", count: 1
    assert_select "a[disabled]", count: 0
  end

  test "rally_button merges caller classes and attributes" do
    render html: rally_button("Go", variant: "ball", href: "#x", class: "extra", id: "cta", data: { turbo: false }, aria: { label: "Go now" })

    assert_select "a#cta.btn.btn--ball.extra[data-turbo='false'][aria-label='Go now']"
  end

  test "rally_button keeps caller aria attributes when loading" do
    render html: rally_button("Go", variant: "court", loading: true, aria: { describedby: "hint" })

    assert_select "button[aria-busy='true'][aria-describedby='hint'][disabled]"
  end

  test "rally_button escapes its label and rejects unknown variants" do
    render html: rally_button("<i>x</i>", variant: "ghost")
    assert_select "span.btn__label i", count: 0
    assert_includes rendered, "&lt;i&gt;x&lt;/i&gt;"

    assert_raises(ArgumentError) { rally_button("x", variant: "primary") }
  end
end
