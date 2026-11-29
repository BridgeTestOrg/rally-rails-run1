# Courts and weather

What the Courts & weather change (RRL-3) added and why. No UI: Live (RRL-4)
and Finder (RRL-5) render on the contracts below.

## What changed

- `data/courts.json` (byte-identical to the brief) is the court data source.
  `Rally::Courts` (`lib/rally/courts.rb`) is its only reader: it parses and
  shape-checks the file once when the module loads and raises
  `Rally::Courts::MalformedData` on a malformed file (wrong court count,
  duplicate ids, unknown time zone, missing launch city, bad coordinates,
  slots, closures, or opening hours other than 07:00-22:00 / 07:00-19:00).
- Local-time logic is pure and takes the instant explicitly:
  `Rally::Zoned` (zone parts, wall time to instant including the spring-forward
  gap, ISO with offset, calendar-day arithmetic) and `Rally::Schedule` (hours,
  closures, today/tomorrow/Saturday, slots, open now, status, next open slot).
- `Rally::Filters.parse(params)` validates the finder query string and never
  raises. `Rally::Courts.query` serves the finder; `Rally::Courts.api` serves
  `/api/courts`, which lists every court matching state, lights and parking
  (it never drops a court for having no slots; `day` does not filter).
- `Rally::Verdict`, `Rally::Weather` (NWS client) and `Rally::Conditions`
  (per-city next open slot plus its forecast hour).
- Routes: `GET /api/courts` and `GET /api/conditions` (JSON, `ActionController::API`).

## Published contracts

```ruby
Rally::ConditionsEntry = Data.define(:city, :state, :available, :next_open, :temp_f, :wind_mph,
  :rain_pct, :verdict, :updated_at, :time_zone, :checked_at)
# next_open: { court_id:, court_name:, time: "ISO with offset" } or nil
Rally::Conditions.call(instant) # => [ConditionsEntry] in CO, CA, NJ order; never raises for weather failures
Rally::CourtRow = Data.define(:id, :name, :city, :state, :time_zone, :courts, :lights, :parking,
  :closed, :status_text, :closed_reason, :slots) # slots: [{ hhmm:, at: "ISO with offset" }]
Rally::Courts.query(filters, instant) # => { rows: [CourtRow], count: Integer }
Rally::Courts.api(filters, instant)   # => [Hash] in the documented /api/courts shape
Rally::Filters.parse(params)          # => Rally::Filters
```

- `checked_at` is the request's schedule snapshot (the instant passed in);
  `updated_at` is when the forecast was fetched. On a live clock a fresh fetch
  can make `updated_at` slightly later than `checked_at`.
- `CourtRow.closed_reason` is the closure reason for the row's target date;
  `count` is the number of rows with `closed: false`.
- `Rally::Court` and `Rally::CourtRow` are defined in `lib/rally/courts.rb`, and
  `Rally::ConditionsEntry` in `lib/rally/conditions.rb`, so in development
  (lazy loading) reach them through `Rally::Courts` / `Rally::Conditions`
  first, as the service methods do.

## Important decisions

- Clock: every time-dependent method takes an `instant`; only the two API
  controllers and the `fetched_at` stamp call `Rally::Clock.now`.
- Weather budget: one 3 s monotonic deadline per city covers both NWS calls and
  their body reads (timeouts set to the time left, no retries, no proxy, no
  redirects, a `Timeout` guard against trickling bodies). The `forecastHourly`
  URL is followed only when its scheme, host and port match `WEATHER_URL`.
  A forecast is validated in full (non-empty periods, ordered intervals,
  numeric °F temperature, a numeric wind speed, rain 0-100 or null) before it
  counts as a success.
- Caching: `Rails.cache` (Solid Cache in production, memory store in
  development and test), key
  `["rally/weather/v1", weather_url, city_key, lat, lon, clock_key]` where
  `clock_key` is the `RALLY_NOW` string or `"live"`, value
  `{ periods:, fetched_at: }`, `expires_in: 10.minutes`. Only successes are
  written; a cache hit older than 10 minutes, or later than the instant, is a
  miss. Cache reads and writes happen on the request thread; the per-city
  threads only do HTTP. Cache-store errors rely on the store's own failsafe
  handling (no custom rescue layer).

## Configuration

- `WEATHER_URL` is now active (default `https://api.weather.gov`). No key or
  credential is needed.
