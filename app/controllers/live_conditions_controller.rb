# GET /live: the live conditions Turbo Frame (no layout). The home page loads
# it right after the page itself, so weather never holds up the page request.
#
# Always 200. Rally::Conditions contains weather failures per city; anything
# else it raises is rescued here and shown as the all-unavailable notice.
# No caching here: Rally::Conditions caches successes only, and a response
# cache would also keep failures.
class LiveConditionsController < ApplicationController
  def show
    instant = Rally::Clock.now
    failed = false

    entries =
      begin
        Rally::Conditions.call(instant)
      rescue StandardError => e
        # The class only: the message could carry upstream or request detail.
        Rails.logger.error("Live conditions failed unexpectedly (#{e.class})")
        failed = true
        []
      end

    no_store
    render partial: "sections/live/frame",
           locals: { entries: entries, instant: instant, failed: failed },
           status: :ok
  end
end
