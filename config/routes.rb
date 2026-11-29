Rails.application.routes.draw do
  root "pages#home"

  # Planted feature endpoints. Their controllers are replaced by the Live and
  # Waitlist tickets.
  get "live", to: "live_conditions#show", as: :live_conditions
  post "waitlist", to: "waitlist_entries#create", as: :waitlist_entries

  # The documented JSON API (Courts & weather, RRL-3).
  namespace :api, defaults: { format: :json } do
    get "courts", to: "courts#index"
    get "conditions", to: "conditions#index"
  end

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check
end
