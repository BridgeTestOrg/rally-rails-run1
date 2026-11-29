# POST /waitlist (RRL-6). One action answers both submission paths:
#
# - Turbo (JavaScript on): a Turbo Stream that updates the contents of
#   #waitlist_panel, 422 for an error and 200 for a result.
# - Plain form post (JavaScript off): an error renders the whole page with
#   status 422; a result redirects to /#waitlist with status 303 and the state
#   in the flash.
#
# The state is a string-keyed hash (it round-trips through the JSON cookie
# flash) that sections/waitlist reads, per Contract C-1. Every response is
# Cache-Control: no-store because it can carry the visitor's address. Nothing
# here logs the address, the params or the SQL values, and no email is sent.
class WaitlistEntriesController < ApplicationController
  def create
    no_store

    signup = WaitlistSignup.new(signup_params)
    state = signup.valid? ? join(signup) : invalid_state(signup)

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.update("waitlist_panel", partial: "sections/waitlist/panel", locals: { state: state }),
          status: error?(state) ? :unprocessable_content : :ok
      end

      format.html do
        if error?(state)
          flash.now[:waitlist] = state
          render "pages/home", status: :unprocessable_content
        else
          flash[:waitlist] = state
          redirect_to root_path(anchor: "waitlist"), status: :see_other
        end
      end
    end
  end

  private
    def signup_params
      params.slice(:email, :city, :level).permit(:email, :city, :level)
    end

    def join(signup)
      result = WaitlistEntry.join(email: signup.email, city: signup.city, level: signup.level, instant: Rally::Clock.now)
      email = WaitlistEntry.normalize_value_for(:email, signup.email)

      if result[:kind] == :joined
        { "status" => "joined", "email" => email, "city_label" => city_label(result[:city]), "place" => result[:place] }
      else
        stored_city = result[:city]
        {
          "status" => "duplicate",
          "email" => email,
          "city_label" => city_label(stored_city),
          "date" => Rally::Format.date(result[:created_at], WaitlistEntry::CITY_TIME_ZONE.fetch(stored_city))
        }
      end
    rescue ActiveRecord::ActiveRecordError => e
      Rails.logger.error("Waitlist sign-up failed (#{e.class.name})")
      {
        "status" => "error",
        "values" => signup.values,
        "errors" => {},
        "server_error" => Rally::Content.get("waitlist.errors.server")
      }
    end

    def invalid_state(signup)
      errors = signup.errors.to_hash.transform_keys(&:to_s).transform_values(&:first)
      { "status" => "error", "values" => signup.values, "errors" => errors }
    end

    def city_label(city)
      Rally::Content.get("waitlist.cities.#{city}")
    end

    def error?(state)
      state["status"] == "error"
    end
end
