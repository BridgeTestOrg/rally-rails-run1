require "test_helper"
require "net/http"

# Contract C-1: the home template takes no controller data and does no clock,
# weather or database work, so it renders under any controller.
class PageCompositionTest < ActionDispatch::IntegrationTest
  test "the home template renders outside PagesController" do
    html = ApplicationController.render(template: "pages/home", layout: "application")

    assert_includes html, ERB::Util.html_escape(Rally::Content.get("hero.headline"))
    %w[live courts how waitlist faq].each { |id| assert_includes html, %(id="#{id}") }
  end

  test "GET / makes no weather request" do
    before = WeatherStub.request_count
    get root_url

    assert_response :success
    assert_equal before, WeatherStub.request_count
  end

  test "GET / runs no database query" do
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" || payload[:cached] }

    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get root_url }

    assert_response :success
    assert_empty queries
  end
end
