# RRL-2 workaround and hand-off record

Epic Implementer run for RRL-2 (Rally foundation). Lists what was delivered
differently from the ticket text, and the steps a human still owns.

## 1. AC-8.1: `bin/brakeman` reports a Ruby security advisory (owner action)

- **Requirement:** AC-8.1, which requires `bin/rubocop`, `bin/brakeman --no-pager`,
  `bin/bundler-audit` and `bin/importmap audit` to pass (CI `lint`, `scan_ruby`
  and `scan_js`).
- **Observed:** Brakeman 8.1.1 reports one High warning: Ruby 3.4.12 (pinned in
  `.ruby-version` and the `Dockerfile` `RUBY_VERSION`) is affected by
  CVE-2026-132825; upgrade to Ruby 3.4.13 or later. So `bin/brakeman` fails.
- **Inherited from the base:** at base `986fadf` the `scan_ruby` checks already
  fail. Brakeman 8.1.0 fails `--ensure-latest`, and `bundler-audit` flags Puma 8.1.1.
  This branch updates Brakeman to 8.1.1 and Puma to 8.1.3. That clears both failures.
  It also means Brakeman 8.1.1 can now detect the Ruby advisory.
- **Delivered:** `bin/rubocop`, `bin/bundler-audit` and `bin/importmap audit` pass
  locally. The Ruby advisory is **not** suppressed (no `config/brakeman.ignore`
  entry) and Ruby is **not** upgraded. A Ruby upgrade changes the platform for
  every ticket, the ticket does not authorize it, and Ruby 3.4.13 is not
  installed on this worker, so the suite could not be verified against it.
- **Human step:** upgrade Ruby to 3.4.13 (or later) in `.ruby-version` and the
  `Dockerfile` `RUBY_VERSION`, run `bundle install` and both test suites, then
  re-run `bin/brakeman --no-pager`. Do this before merging into the epic branch,
  or as a separate change the epic depends on.

## 2. AC-8 and AC-8.6: CI on this pull request (planned hand-off)

- **Criterion:** "CI is green on this PR", and the `test` and `system-test` jobs
  run for a PR into `epic/**`.
- **Local evidence:** `bin/rails test` (45 runs, 0 failures) and
  `bin/rails test:system` (17 runs, 0 failures) pass locally. The workflow keeps
  the unfiltered `pull_request` trigger and all five jobs.
- **Human step:** confirm the pull request's checks. Expect `scan_ruby` to stay
  red until item 1 is done.

## 3. AC-1.1: compared screenshots attached to the PR (planned hand-off)

- **Criterion:** the PR attaches the screenshots compared with the comps.
- **Delivered:** `test/system/page_test.rb` saves desktop and phone comp-region
  screenshots to `tmp/screenshots/comps/`. CI uploads `tmp/screenshots` as the
  `screenshots` artifact on every run (`if: always()`). Local measurement put
  Foundation element edges within 4px of comps 02, 03, 12 and 18.
- **Deliberate deviation:** at 390px the hero drawing is 247px tall, not the comp's
  224px. Requirement 6 and the accepted review decision say the whole ball and
  net must stay above the card, but in the comp the card covers the net.
- **Human step:** download the `screenshots` artifact from the PR's CI run and
  attach the comp-region images to the PR.

## 4. Harness note: Capybara reset fallback

`test/support/capybara_chrome_reset.rb` works around Capybara 3.40, whose
between-test reset sends `Storage.clearDataForOrigin` with origin `"*"`; Chrome
158 rejects that and errors every system test. The fallback clears cookies and
the app server origin instead. Remove it once Capybara clears storage per
origin itself.
