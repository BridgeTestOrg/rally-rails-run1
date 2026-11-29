# Planted placeholder. Ticket 5, Waitlist (RRL-6), replaces this controller
# entirely. It deliberately reads, logs and stores none of the submitted fields.
class WaitlistEntriesController < ApplicationController
  def create
    redirect_to root_path(anchor: "waitlist"), status: :see_other
  end
end
