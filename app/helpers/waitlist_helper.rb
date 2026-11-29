# Presentation for the waitlist section (sections/waitlist). Contract C-1: the
# state comes from the flash only (set by WaitlistEntriesController), so the
# partials render under any controller and HTTP method. Nothing here changes
# the state or adds copy.
module WaitlistHelper
  STATUSES = %w[ idle error joined duplicate ].freeze
  IDLE_STATE = { "status" => "idle" }.freeze
  IDLE_LEVEL = "new"

  # The state to render: the flash's waitlist state, or the idle form.
  def waitlist_state(flash)
    state = flash[:waitlist]
    return IDLE_STATE unless state.is_a?(Hash)

    state = state.stringify_keys
    STATUSES.include?(state["status"]) ? state : IDLE_STATE
  end

  def waitlist_result?(state)
    %w[ joined duplicate ].include?(state["status"])
  end

  # The values the form shows. Idle: an empty email, the first city and "new".
  # Error: the submitted email, and the submitted city and level when they are
  # valid; an invalid city falls back to the first option and an invalid level
  # leaves every radio unchecked.
  def waitlist_form_values(state)
    if state["status"] == "error"
      values = state["values"].is_a?(Hash) ? state["values"] : {}
      city = values["city"].to_s
      level = values["level"].to_s
      {
        email: values["email"].to_s,
        city: WaitlistEntry::CITIES.include?(city) ? city : WaitlistEntry::CITIES.first,
        level: WaitlistEntry::LEVELS.include?(level) ? level : nil
      }
    else
      { email: "", city: WaitlistEntry::CITIES.first, level: IDLE_LEVEL }
    end
  end

  # The error message for a field, or nil.
  def waitlist_error(state, field)
    errors = state["errors"]
    message = errors[field.to_s] if errors.is_a?(Hash)
    message.presence
  end

  def waitlist_error_id(field)
    "waitlist-#{field}-error"
  end

  # aria-invalid and aria-describedby for a control whose field has an error.
  def waitlist_error_aria(state, field)
    return {} unless waitlist_error(state, field)

    { invalid: "true", describedby: waitlist_error_id(field) }
  end

  def waitlist_city_options
    WaitlistEntry::CITIES.map { |city| [ copy("waitlist.cities.#{city}"), city ] }
  end
end
