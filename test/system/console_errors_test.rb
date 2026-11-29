require "application_system_test_case"

class ConsoleErrorsTest < ApplicationSystemTestCase
  test "a page console.error is detected by the collector, which is then cleared" do
    visit root_path
    collect_console_errors

    page.execute_script("console.error('rally-console-probe')")

    assert wait_for_console_error("rally-console-probe"), "console.error was not detected"
    assert_empty collect_console_errors
  end

  test "a thrown error is detected by the collector, which is then cleared" do
    visit root_path
    collect_console_errors

    page.execute_script("setTimeout(function () { throw new Error('rally-thrown-probe') }, 0)")

    assert wait_for_console_error("rally-thrown-probe"), "thrown error was not detected"
    assert_empty collect_console_errors
  end

  private
    # Polls the browser log (which only fills asynchronously) for a matching
    # SEVERE entry, up to Capybara's wait time.
    def wait_for_console_error(marker)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + Capybara.default_max_wait_time
      loop do
        return true if collect_console_errors.any? { |entry| entry.message.include?(marker) }
        return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

        sleep 0.05
      end
    end
end
