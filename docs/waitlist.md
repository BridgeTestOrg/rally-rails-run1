# Waitlist

What the Waitlist change (RRL-6) added and why.

## What changed

- `#waitlist` is now the working "Get on the court list" form (comps 13-17):
  email, city and skill level, with error, "Joining…", already-on-the-list and
  success states. It works with JavaScript off as a plain form post.
- `POST /waitlist` (`WaitlistEntriesController#create`) replaces Foundation's
  placeholder. The form fields are top-level `email`, `city`
  (`highlands-ranch`, `santa-monica`, `hoboken`) and `level` (`new`, `mid`,
  `pro`).
  - JavaScript on (Turbo): a Turbo Stream updates the contents of
    `#waitlist_panel`; 422 for field errors, 200 for a result.
  - JavaScript off: an error renders the whole page with status 422 and the
    input kept; a result redirects (303) to `/#waitlist` with the state in the
    flash.
- `WaitlistSignup` (Active Model) validates on the server; messages come from
  `content/rally.json` (`waitlist.errors.*`).
- `WaitlistEntry.join(email:, city:, level:, instant:)` stores each normalized
  email (stripped, lower-cased) once and returns the visitor's place for the
  city, or the stored city and date for a duplicate.

## Important decisions

- **One row per email, even under concurrency.** The join's first statement is
  `INSERT … ON CONFLICT ("email") DO NOTHING RETURNING`, inside a transaction
  (SQLite `BEGIN IMMEDIATE`). The unique index decides the winner; there is no
  read before the write, and a duplicate never changes the stored city, level
  or `created_at`.
- **Time.** `created_at` is `Rally::Clock.now` passed in by the controller
  (so `RALLY_NOW` applies). The duplicate date is formatted in the stored
  city's time zone.
- **Privacy.** No email is ever sent. The join runs with the SQL log
  silenced, so the address never reaches a log; a database failure logs only a
  generic message and the exception class. `email` is already in
  `filter_parameters`. Every response is `Cache-Control: no-store`, the result
  card and error messages are `data-turbo-temporary`, and the form clears the
  typed email before Turbo caches the page. The address travels back only to
  its own submitter (Turbo Stream body or the encrypted session cookie flash).
- Contract C-1 holds: the section reads only `flash` (`WaitlistHelper`), so
  the JavaScript-off 422 renders `pages/home` with every other section intact.

## Configuration

- `DATABASE_PATH` (active now): the primary SQLite file for development and
  production, default `data/rally.db`. Tests always use
  `storage/test.sqlite3`. `config/deploy.yml` sets `DATABASE_PATH:
  storage/rally.db` so production sign-ups live on the `/rails/storage` volume
  and survive redeploys. Production's cache, queue and cable databases are
  unchanged.

## Migration and data safety

- Migration `db/migrate/20261129120000_create_waitlist_entries.rb` creates
  `waitlist_entries` (`email`, `city`, `level`, `created_at`, all non-null; no
  `updated_at`), a unique index on `email`, an index on `city`, and check
  constraints limiting `city` and `level` to the allow-lists.
- It runs through `bin/rails db:prepare`, which `bin/setup` and
  `bin/docker-entrypoint` already call; a second run changes nothing. Check
  with `bin/rails db:migrate:status`.
- Try it against a throwaway file first:
  `DATABASE_PATH=tmp/check/rally.db bin/rails db:prepare`.
- Recovery: the migration is reversible (`bin/rails db:rollback`), but rolling
  back drops the table and every sign-up. Copy the database file first (stop
  the app, then copy `DATABASE_PATH` together with any `-wal`/`-shm` files);
  restore by putting the copy back while the app is stopped.
