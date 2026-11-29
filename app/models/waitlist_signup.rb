# The submitted waitlist form (RRL-6). Keeps the raw values the visitor sent,
# including unknown city or level codes, so the form can show them again; it
# only validates. Messages come from content/rally.json.
class WaitlistSignup
  include ActiveModel::Model
  include ActiveModel::Attributes

  EMAIL_FORMAT = /\A[^\s@]+@[^\s@]+\.[^\s@]+\z/
  EMAIL_MAX_LENGTH = 254

  attribute :email, :string
  attribute :city, :string
  attribute :level, :string

  validate :email_must_be_valid
  validate :city_must_be_allowed
  validate :level_must_be_allowed

  # The submitted values as a string-keyed hash, e.g. to render the form again.
  def values
    { "email" => email.to_s, "city" => city.to_s, "level" => level.to_s }
  end

  private
    def email_must_be_valid
      stripped = email.to_s.strip
      return if stripped.length <= EMAIL_MAX_LENGTH && stripped.match?(EMAIL_FORMAT)

      errors.add(:email, Rally::Content.get("waitlist.errors.email"))
    end

    def city_must_be_allowed
      errors.add(:city, Rally::Content.get("waitlist.errors.city")) unless WaitlistEntry::CITIES.include?(city)
    end

    def level_must_be_allowed
      errors.add(:level, Rally::Content.get("waitlist.errors.level")) unless WaitlistEntry::LEVELS.include?(level)
    end
end
