require "test_helper"

# Server-side validation of the waitlist form (RRL-6). Messages come from
# content/rally.json and the submitted values are never rewritten.
class WaitlistSignupTest < ActiveSupport::TestCase
  def content(key) = Rally::Content.get(key)

  def signup(email: "sam@example.com", city: "highlands-ranch", level: "mid")
    WaitlistSignup.new(email: email, city: city, level: level)
  end

  # A syntactically valid address of exactly the given length.
  def address_of_length(length)
    domain = "@example.com"
    "#{"a" * (length - domain.length)}#{domain}"
  end

  test "a valid email, city and level pass" do
    assert_predicate signup, :valid?
  end

  test "every city and level in the allow-lists passes" do
    WaitlistEntry::CITIES.product(WaitlistEntry::LEVELS).each do |city, level|
      assert_predicate signup(city: city, level: level), :valid?, "#{city} / #{level}"
    end
  end

  test "surrounding spaces are ignored for validation but the raw value is kept" do
    form = signup(email: "  Sam@Example.com  ")

    assert_predicate form, :valid?
    assert_equal "  Sam@Example.com  ", form.email
    assert_equal "  Sam@Example.com  ", form.values["email"]
  end

  test "an email of exactly 254 characters passes, even with surrounding spaces" do
    email = address_of_length(254)
    assert_equal 254, email.length

    assert_predicate signup(email: email), :valid?
    assert_predicate signup(email: " #{email} "), :valid?
  end

  test "an email over 254 characters is rejected" do
    form = signup(email: address_of_length(255))

    assert_not form.valid?
    assert_equal [ content("waitlist.errors.email") ], form.errors[:email]
  end

  test "malformed and blank emails are rejected with the content message" do
    [ "sam@", "sam", "sam@example", "@example.com", "sam @example.com", "sam@exa mple.com", "sam@@example.com", "", "   ", nil ].each do |email|
      form = signup(email: email)

      assert_not form.valid?, "#{email.inspect} should be invalid"
      assert_equal [ content("waitlist.errors.email") ], form.errors[:email], email.inspect
      assert_empty form.errors[:city]
      assert_empty form.errors[:level]
    end
  end

  test "a missing or unknown city is rejected and the raw value is kept" do
    [ nil, "", "denver", "Highlands-Ranch", " hoboken" ].each do |city|
      form = signup(city: city)

      assert_not form.valid?, "#{city.inspect} should be invalid"
      assert_equal [ content("waitlist.errors.city") ], form.errors[:city], city.inspect
      assert_equal city.to_s, form.values["city"]
    end
  end

  test "a missing or unknown level is rejected and the raw value is kept" do
    [ nil, "", "expert", "NEW" ].each do |level|
      form = signup(level: level)

      assert_not form.valid?, "#{level.inspect} should be invalid"
      assert_equal [ content("waitlist.errors.level") ], form.errors[:level], level.inspect
      assert_equal level.to_s, form.values["level"]
    end
  end

  test "every invalid field reports its own message at once" do
    form = signup(email: "sam@", city: "paris", level: "expert")

    assert_not form.valid?
    assert_equal content("waitlist.errors.email"), form.errors[:email].sole
    assert_equal content("waitlist.errors.city"), form.errors[:city].sole
    assert_equal content("waitlist.errors.level"), form.errors[:level].sole
    assert_equal({ "email" => "sam@", "city" => "paris", "level" => "expert" }, form.values)
  end
end
