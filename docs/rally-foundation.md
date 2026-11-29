# Rally foundation

What the Foundation change (RRL-2) added and why.

## What changed

- `/` now renders the Rally page frame: header, hero with a CSS court drawing and
  a time-zone "Near you" card, How it works, FAQ, footer, and heading-only shells
  for Live (`#live`), Finder (`#courts`) and Waitlist (`#waitlist`).
- All copy comes from `content/rally.json` (copied byte-for-byte from the brief)
  through `Rally::Content` and `ContentHelper`. Copy is always ERB-escaped.
- Time: `Rally::Clock.now` is the single clock and honors `RALLY_NOW`.
  `Rally::Format` formats an instant in an explicit IANA zone and never uses the
  process time zone.
- Shared components: `rally_badge(variant, text)` and
  `rally_button(text, variant:, href: nil, type: "button", loading: false, **html)`.
- Placeholder endpoints: `GET /live` (204) and `POST /waitlist` (303 to
  `/#waitlist`). Their owning tickets replace them; nothing reads or stores the
  posted fields.
- CI builds production assets after the unit tests.

## Important decisions

- The hero card is always server-rendered with the default copy. The Stimulus
  `hero-card` controller swaps it after load when the browser's time zone is one
  of the `hero.card.byTimeZone` keys, using `textContent` only.
- The court drawing is a two-row grid with equal rows, so the net and ball stay
  above the card; when the card needs more space the drawing grows rather than
  clipping text. The illustration layer carries `role="img"`; the card is a
  sibling so its text stays in the accessibility tree.
- Fonts (Bricolage Grotesque, Inter) are self-hosted Latin WOFF2 files in
  `app/assets/fonts/` with their SIL OFL licenses. No request goes to Google.
- Generated PWA templates were removed; the PWA is not part of the page.

## Configuration

- `RALLY_NOW` is active now. `WEATHER_URL` and `DATABASE_PATH` were reserved for
  RRL-3 and RRL-6 and are now active (see the README and `docs/waitlist.md`).
- `.gitignore` ignores `/rally-brief/` (brief attachments) and `/data/rally.db*`.

## Data safety

Foundation adds no migration and stores no data.
