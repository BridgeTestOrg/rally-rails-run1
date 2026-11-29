# Rally

Pre-launch page for Rally: which public outdoor pickleball courts in Highlands
Ranch, Santa Monica and Hoboken are open and playable. Rails 8.1 app (SQLite,
importmap, Stimulus, Turbo, minitest).

## Requirements

Ruby 3.4.13 (see `.ruby-version`) and Bundler. System tests also need Google
Chrome.

## Run

```bash
bundle install
bin/rails db:prepare
bin/rails server        # http://localhost:3000
```

## Settings

Server-side environment variables. They are read on the server only.

| Setting | Status | What it does |
|---|---|---|
| `RALLY_NOW` | Active now (Foundation) | Replaces the clock everywhere. An ISO 8601 instant with an explicit offset (`Z` or `±HH:MM`), e.g. `2026-11-17T17:40:00-07:00`. A value without an offset, or one that does not parse, raises an error naming `RALLY_NOW`. Unset in normal use. All code reads time through `Rally::Clock.now`. |
| `WEATHER_URL` | Active now (Courts & weather) | The weather service base URL, default `https://api.weather.gov`. Read on every request by `Rally::Weather`, the only outbound HTTP client; it is the only host called and no key is sent. Tests point it at the local stub. |
| `DATABASE_PATH` | Active now (Waitlist) | The SQLite file for waitlist sign-ups (development and production's primary database), default `data/rally.db` (ignored by git). Read when Rails loads `config/database.yml`. The test database is always `storage/test.sqlite3` and never reads it. Kamal sets it to `storage/rally.db` on the persistent volume. See `docs/waitlist.md`. |

## Test

```bash
bin/rails test           # unit, helper, controller and integration tests
bin/rails test:system    # browser tests (headless Chrome)
bin/rubocop
bin/brakeman
```

Tests run with `RALLY_NOW` frozen at the comp time
(`2026-11-17T17:40:00-07:00`) and `WEATHER_URL` pointed at a local in-process
stub (`test/support/weather_stub.rb`), so no test calls a real service.

## Where things live

- `content/rally.json`: every visible string. Views read it with `copy(key)` and
  `copy_fill(key, **values)`; never hard-code copy in a template.
- `lib/rally/`: `Rally::Content`, `Rally::Format` (local-time formatting) and
  `Rally::Clock` (the only clock read in `app/` and `lib/`).
- `app/helpers/components_helper.rb`: `rally_badge` and `rally_button`.
- `app/views/pages/home.html.erb`: the page composition and Contract C-1.
- `app/views/sections/{live,finder,waitlist}/`: one folder per later feature.

## Extending the page (later tickets)

- Fill in your own section folder under `app/views/sections/`. Derive section
  data in your own helper from `params`, `flash` and `Rally::Clock.now` only
  (Contract C-1).
- Add styles in a new stylesheet such as `app/assets/stylesheets/live.css`,
  with your own class prefix. `stylesheet_link_tag :app` already loads it.
- Add tests as new files under `test/` (system tests inherit
  `ApplicationSystemTestCase` and its console-error check). No shared file needs
  editing.
- Ticket 2 (Courts & weather) adds the `/api` routes and extends the weather
  stub. Tickets 3 (Live) and 5 (Waitlist) replace the planted
  `LiveConditionsController` and `WaitlistEntriesController`.
