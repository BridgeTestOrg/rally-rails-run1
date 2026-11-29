# Fails a browser test when the page logged a SEVERE console entry (a
# console.error or an uncaught error). Included in ApplicationSystemTestCase.
module ConsoleErrors
  extend ActiveSupport::Concern

  included do
    teardown do
      errors = collect_console_errors
      assert errors.empty?, "Browser console errors:\n#{errors.map(&:message).join("\n")}"
    end
  end

  # Returns the SEVERE browser log entries since the last call. Reading the log
  # drains it, so a second call starts empty.
  def collect_console_errors
    browser = page.driver.browser
    return [] unless browser.respond_to?(:logs)

    browser.logs.get(:browser).select { |entry| entry.level == "SEVERE" }
  end
end
