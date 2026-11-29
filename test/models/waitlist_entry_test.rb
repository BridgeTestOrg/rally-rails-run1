require "test_helper"

# WaitlistEntry.join against the real SQLite test database (RRL-6, AC-7.3).
class WaitlistEntryTest < ActiveSupport::TestCase
  INSTANT = Time.iso8601(RALLY_COMP_NOW)

  def join(email, city: "highlands-ranch", level: "mid", instant: INSTANT)
    WaitlistEntry.join(email: email, city: city, level: level, instant: instant)
  end

  # Every SQL statement run inside the block, with its transaction id.
  def capture_sql
    statements = []
    callback = lambda do |_name, _start, _finish, _id, payload|
      next if payload[:name] == "SCHEMA"

      statements << { sql: payload[:sql], transaction: payload[:transaction]&.uuid }
    end
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }
    statements
  end

  # Everything Active Record logs inside the block at debug level.
  def capture_log
    io = StringIO.new
    logger = ActiveSupport::Logger.new(io)
    logger.level = :debug
    saved = ActiveRecord::Base.logger
    ActiveRecord::Base.logger = logger
    yield
    io.string
  ensure
    ActiveRecord::Base.logger = saved
  end

  test "places count sign-ups per city, including the new one" do
    assert_equal({ kind: :joined, city: "highlands-ranch", place: 1 }, join("one@example.com"))
    assert_equal({ kind: :joined, city: "highlands-ranch", place: 2 }, join("two@example.com"))
    assert_equal({ kind: :joined, city: "santa-monica", place: 1 }, join("three@example.com", city: "santa-monica"))
    assert_equal({ kind: :joined, city: "highlands-ranch", place: 3 }, join("four@example.com", level: "pro"))
  end

  test "the stored row has the normalized email, the city, the level and the given instant" do
    join("  Sam@Example.COM ", city: "hoboken", level: "new")

    entry = WaitlistEntry.sole
    assert_equal "sam@example.com", entry.email
    assert_equal "hoboken", entry.city
    assert_equal "new", entry.level
    assert_equal INSTANT, entry.created_at
  end

  test "created_at is the instant passed in, not the clock" do
    other = Time.utc(2025, 1, 2, 3, 4, 5)
    ENV["RALLY_NOW"] = "2031-06-01T00:00:00Z"
    join("sam@example.com", instant: other)

    assert_equal other, WaitlistEntry.sole.created_at
  end

  test "a duplicate in another case or with spaces returns the first row's city and created_at and changes nothing" do
    join("sam@example.com", city: "highlands-ranch", level: "mid", instant: INSTANT)
    before = WaitlistEntry.sole.attributes

    [ "SAM@example.com", "  sam@EXAMPLE.com  ", "sam@example.com" ].each do |email|
      result = join(email, city: "hoboken", level: "pro", instant: INSTANT + 86_400)

      assert_equal({ kind: :duplicate, city: "highlands-ranch", created_at: INSTANT }, result, email.inspect)
    end

    assert_equal 1, WaitlistEntry.count
    assert_equal before, WaitlistEntry.sole.attributes
  end

  test "a duplicate does not take a place in the other city" do
    join("sam@example.com", city: "highlands-ranch")
    join("sam@example.com", city: "hoboken")

    assert_equal({ kind: :joined, city: "hoboken", place: 1 }, join("pat@example.com", city: "hoboken"))
  end

  test "the insert is the first statement, uses ON CONFLICT DO NOTHING, and the count shares its transaction" do
    statements = capture_sql { join("sam@example.com") }
    sql = statements.map { |s| s[:sql] }

    first_row_statement = sql.index { |s| s.match?(/waitlist_entries/i) }
    assert_match(/\AINSERT INTO "waitlist_entries"/, sql[first_row_statement])
    assert_includes sql[first_row_statement], %(ON CONFLICT ("email") DO NOTHING)
    assert_includes sql[first_row_statement], "RETURNING"

    insert = statements[first_row_statement]
    count = statements.find { |s| s[:sql].match?(/SELECT COUNT\(\*\) FROM "waitlist_entries"/) }
    assert count, "expected a place count"
    assert_not_nil insert[:transaction]
    assert_equal insert[:transaction], count[:transaction]
    assert_empty sql.grep(/\AUPDATE/i)
  end

  test "a duplicate reads only after its conflict-safe insert, in the same transaction, and never updates" do
    join("sam@example.com")
    statements = capture_sql { join("SAM@example.com", city: "hoboken") }
    sql = statements.map { |s| s[:sql] }

    insert_at = sql.index { |s| s.start_with?(%(INSERT INTO "waitlist_entries")) }
    select_at = sql.index { |s| s.match?(/\ASELECT .*FROM "waitlist_entries"/) }
    assert insert_at && select_at
    assert_operator insert_at, :<, select_at
    assert_equal statements[insert_at][:transaction], statements[select_at][:transaction]
    assert_empty sql.grep(/\A(UPDATE|DELETE)/i)
  end

  test "no address reaches the SQL log for a new sign-up or a duplicate" do
    log = capture_log do
      join("private.person@example.com")
      join("PRIVATE.person@example.com", city: "hoboken")
    end

    assert_not_includes log.downcase, "private.person"
  end

  test "the database rejects a second row with the same email" do
    WaitlistEntry.create!(email: "sam@example.com", city: "hoboken", level: "new", created_at: INSTANT)

    assert_raises(ActiveRecord::RecordNotUnique) do
      WaitlistEntry.create!(email: "sam@example.com", city: "santa-monica", level: "pro", created_at: INSTANT)
    end
  end

  test "the database rejects a city or level outside the allow-lists" do
    assert_raises(ActiveRecord::StatementInvalid) do
      WaitlistEntry.insert!({ email: "a@example.com", city: "paris", level: "new", created_at: INSTANT }, record_timestamps: false)
    end
    assert_raises(ActiveRecord::StatementInvalid) do
      WaitlistEntry.insert!({ email: "b@example.com", city: "hoboken", level: "expert", created_at: INSTANT }, record_timestamps: false)
    end
    assert_equal 0, WaitlistEntry.count
  end

  test "the database rejects missing columns" do
    { email: nil, city: nil, level: nil, created_at: nil }.each_key do |column|
      row = { email: "c@example.com", city: "hoboken", level: "new", created_at: INSTANT }.merge(column => nil)

      assert_raises(ActiveRecord::NotNullViolation, column.to_s) do
        WaitlistEntry.insert!(row, record_timestamps: false)
      end
    end
  end

  test "the schema has a unique email index, a city index and no updated_at" do
    connection = WaitlistEntry.connection
    indexes = connection.indexes(:waitlist_entries).to_h { |index| [ index.columns, index.unique ] }

    assert_equal true, indexes[[ "email" ]]
    assert_equal false, indexes[[ "city" ]]
    assert_equal %w[ city created_at email id level ], connection.columns(:waitlist_entries).map(&:name).sort
    assert_equal %w[ waitlist_entries_city_allowed waitlist_entries_level_allowed ],
      connection.check_constraints(:waitlist_entries).map(&:name).sort
  end
end
