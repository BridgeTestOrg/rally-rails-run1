# RRL-6 workaround and hand-off record

## AC-7.1: PR attaches the compared screenshots (minor, informational)

- **Requirement:** "Verification: the PR attaches the compared screenshots" (waitlist in
  each state at 1280px and 390px against comps 13-17 and its region in comp 01).
- **What was delivered instead:** `test/system/waitlist_test.rb` ("waitlist-region
  screenshots for comps 13 to 17 ...") writes every state's region screenshot to
  `tmp/screenshots/comps/{desktop,phone}-{01,13,14,15,16,17}-*.png` on each run. The
  implementer compared them with the comps (downloaded from the ticket into the
  git-ignored `rally-brief/`). Measured at 1280px against comp 13, the card is at
  611/72, 585px wide (comp: 611/72, 585px), the email input top is at 129px (129px),
  the button top at 397px (394px) and the card bottom at 511px (508px). At 390px the
  card top is at 369px (373px), the email input at 426px (430px) and the button at
  694px (695px). The computed-style checks (28px card padding, 20px field gap, 10px
  input radius, 48px button, 44px controls, no overflow from 320px) are asserted by
  the same test file.
- **Not done unattended:** uploading the images to the pull request. Publishing images
  to an external service was left to a person.
- **Human step still owed (before merging into the epic branch):** run
  `bin/rails test test/system/waitlist_test.rb -n "/screenshots/"`, then attach the
  PNGs from `tmp/screenshots/comps/` (desktop and phone, 01 and 13-17) to the PR next
  to the matching comps.
- **Environment note:** the local system-test Chrome shows a classic 15px scrollbar,
  so "390px" phone captures have a 375px layout width. The comps assume overlay
  scrollbars. Layout fidelity at exactly 390px was measured separately with device
  emulation and no scrollbar (numbers above).
