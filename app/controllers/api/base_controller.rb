module Api
  # JSON-only API controllers: no sessions, cookies, CSRF or browser checks.
  class BaseController < ActionController::API
  end
end
