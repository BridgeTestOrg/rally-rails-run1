require "test_helper"

# Browser tests: headless Chrome at 1280x800 with the browser console captured.
# Every subclass inherits the console-error check.
class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1280, 800 ] do |options|
    options.add_option("goog:loggingPrefs", { browser: "ALL" })
  end

  include ConsoleErrors
  include BrowserHelpers
end

# JavaScript-off tests: the rack_test driver runs no JavaScript at all.
class NoJsSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :rack_test
end
