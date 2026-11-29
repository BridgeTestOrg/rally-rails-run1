require "capybara/selenium/driver"
require "capybara/selenium/driver_specializations/chrome_driver"

# Capybara 3.40 resets Chrome between tests with
# Storage.clearDataForOrigin(origin: "*"). Current Chrome rejects "*" as an
# invalid URL, which errors every system test's teardown. Fall back to clearing
# cookies and the app server origin's storage explicitly. Remove this once
# Capybara clears storage per origin itself.
module CapybaraChromeStorageReset
  private
    def execute_cdp(cmd, params = {})
      super
    rescue Selenium::WebDriver::Error::InvalidArgumentError
      raise unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

      super("Network.clearBrowserCookies")
      origin = Capybara.current_session.server&.base_url
      super(cmd, params.merge(origin: origin)) if origin
    end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(CapybaraChromeStorageReset)
