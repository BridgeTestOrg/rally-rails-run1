# Waitlist sign-ups (RRL-6). The allow-lists are literal on purpose: a versioned
# migration must not depend on application constants that may change later.
class CreateWaitlistEntries < ActiveRecord::Migration[8.1]
  def change
    create_table :waitlist_entries do |t|
      t.string :email, null: false
      t.string :city, null: false
      t.string :level, null: false
      t.datetime :created_at, null: false
    end

    add_index :waitlist_entries, :email, unique: true
    add_index :waitlist_entries, :city

    add_check_constraint :waitlist_entries,
      "city IN ('highlands-ranch', 'santa-monica', 'hoboken')",
      name: "waitlist_entries_city_allowed"
    add_check_constraint :waitlist_entries,
      "level IN ('new', 'mid', 'pro')",
      name: "waitlist_entries_level_allowed"
  end
end
