# Viewport, time-zone and media emulation for Selenium system tests, through
# Chrome DevTools. Every override is cleared after each test, even on failure,
# because the browser session is reused between tests.
module BrowserHelpers
  extend ActiveSupport::Concern

  included do
    teardown { reset_browser_emulation }
  end

  # Sets the layout viewport to exactly width x height CSS pixels.
  def resize_viewport(width, height)
    cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: false)
  end

  # Runs the block with Chrome's time zone overridden. Call visit inside it.
  def browser_time_zone(time_zone)
    cdp("Emulation.setTimezoneOverride", timezoneId: time_zone)
    yield
  ensure
    cdp("Emulation.setTimezoneOverride", timezoneId: "")
  end

  def emulate_reduced_motion
    cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ])
  end

  private
    def cdp(command, **params)
      page.driver.browser.execute_cdp(command, **params)
    end

    def reset_browser_emulation
      return unless page.driver.browser.respond_to?(:execute_cdp)

      cdp("Emulation.clearDeviceMetricsOverride")
      cdp("Emulation.setTimezoneOverride", timezoneId: "")
      cdp("Emulation.setEmulatedMedia", features: [])
    end
end
