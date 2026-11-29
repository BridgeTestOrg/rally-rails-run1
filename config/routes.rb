Rails.application.routes.draw do
  root "pages#home"

  # Planted feature endpoints. Their controllers are replaced by the Live and
  # Waitlist tickets; Ticket 2 adds the /api routes.
  get "live", to: "live_conditions#show", as: :live_conditions
  post "waitlist", to: "waitlist_entries#create", as: :waitlist_entries

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check
end
