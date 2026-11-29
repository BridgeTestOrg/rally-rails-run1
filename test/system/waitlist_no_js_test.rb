require "application_system_test_case"

# The waitlist with JavaScript off (RRL-6, AC-7): the form is a plain POST.
# A sign-up redirects (303) back to /#waitlist with the result; a bad email
# renders the whole page with status 422, the input kept and the error shown.
class WaitlistNoJsTest < NoJsSystemTestCase
  def content(key) = Rally::Content.get(key)

  def fill_and_submit(email:, city: "highlands-ranch", level: "mid")
    visit "/"
    within "#waitlist" do
      fill_in content("waitlist.fields.email"), with: email
      select content("waitlist.cities.#{city}"), from: content("waitlist.fields.city")
      choose content("waitlist.levels.#{level}"), allow_label_click: true
      click_button content("waitlist.submit")
    end
  end

  test "a valid post renders the success panel after the redirect" do
    fill_and_submit(email: "sam@example.com", city: "santa-monica", level: "new")

    assert_current_path "/"
    within "#waitlist_panel" do
      assert_selector ".badge", text: content("waitlist.success.badge")
      assert_selector "h3", text: "You're #1 for Santa Monica, CA."
      assert_text "We'll email sam@example.com when your courts open."
      assert_link content("waitlist.success.cta"), href: "#courts"
    end
    assert_equal 1, WaitlistEntry.count
  end

  test "the same email again renders the already-on-the-list panel with the join date" do
    fill_and_submit(email: "sam@example.com")
    fill_and_submit(email: "SAM@example.com", city: "hoboken")

    within "#waitlist_panel" do
      assert_selector "h3", text: content("waitlist.duplicate.title")
      assert_text "sam@example.com joined the Highlands Ranch, CO list on 17 Nov."
    end
    assert_equal 1, WaitlistEntry.count
  end

  test "a bad email renders the error with the input kept and the rest of the page intact" do
    fill_and_submit(email: "sam@", city: "hoboken", level: "pro")

    assert_equal 422, page.status_code
    within "#waitlist_panel" do
      assert_selector "#waitlist-email-error", text: content("waitlist.errors.email")
      assert_equal "sam@", find_field(content("waitlist.fields.email")).value
      assert_equal "hoboken", find_field(content("waitlist.fields.city")).value
      assert find("#waitlist-level-pro", visible: :all).checked?
    end
    assert_selector "section#courts .finder-row", minimum: 1
    assert_selector "section#faq details", count: 5
    assert_equal 0, WaitlistEntry.count
  end
end
