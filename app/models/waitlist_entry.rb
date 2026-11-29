# One waitlist sign-up (RRL-6). Each normalized email is stored once; the
# unique index on email, not Ruby, decides which of two simultaneous requests
# wins. The model never reads the clock: callers pass Rally::Clock.now.
class WaitlistEntry < ApplicationRecord
  CITIES = %w[ highlands-ranch santa-monica hoboken ].freeze
  LEVELS = %w[ new mid pro ].freeze

  # Matches the cities in data/courts.json without loading the courts code.
  CITY_TIME_ZONE = {
    "highlands-ranch" => "America/Denver",
    "santa-monica" => "America/Los_Angeles",
    "hoboken" => "America/New_York"
  }.freeze

  normalizes :email, with: ->(email) { email.strip.downcase }

  # Stores the sign-up unless the email is already on the list.
  #
  # The first statement is one INSERT ... ON CONFLICT ("email") DO NOTHING
  # RETURNING, so there is no read before the write. Rails opens SQLite
  # transactions with BEGIN IMMEDIATE, so the place count sees a consistent
  # table. A duplicate never changes the stored row.
  #
  # Returns { kind: :joined, city:, place: } or
  # { kind: :duplicate, city: stored_city, created_at: stored_created_at }.
  def self.join(email:, city:, level:, instant:)
    email = normalize_value_for(:email, email)

    # The SQL log would show the address (the insert inlines it, and the
    # lookup's value can appear in the logged SQL), so the whole operation runs
    # with the SQL log silenced. Errors still raise to the caller.
    logger_silence do
      transaction do
        inserted = insert(
          { email: email, city: city, level: level, created_at: instant },
          unique_by: :email, returning: %w[ created_at ], record_timestamps: false
        )

        if inserted.rows.any?
          { kind: :joined, city: city, place: where(city: city).count }
        else
          stored = find_by!(email: email)
          { kind: :duplicate, city: stored.city, created_at: stored.created_at }
        end
      end
    end
  end

  def self.logger_silence(&block)
    logger ? logger.silence(&block) : yield
  end
  private_class_method :logger_silence
end
