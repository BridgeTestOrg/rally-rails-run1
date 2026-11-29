require "test_helper"
require "net/http"

# The weather stub's NWS-shaped routes and scenarios (RRL-3).
class WeatherStubTest < ActiveSupport::TestCase
  COORDINATES = { "CO" => "39.548,-104.969", "CA" => "34.0063,-118.4823", "NJ" => "40.737,-74.0283" }.freeze

  def get(url, user_agent: "stub test")
    uri = URI(url)
    Net::HTTP.start(uri.host, uri.port, nil, read_timeout: 10) do |http|
      http.request(Net::HTTP::Get.new(uri, "User-Agent" => user_agent))
    end
  end

  def hits(scenario)
    JSON.parse(get("#{WeatherStub.url(scenario)}/__hits").body)
  end

  test "each scenario has its own server, fixed for the process" do
    urls = WeatherStub::SCENARIOS.map { |scenario| WeatherStub.url(scenario) }

    assert_equal urls.size, urls.uniq.size
    assert_equal WeatherStub.url, WeatherStub.url(:ok)
    assert_equal urls.first, WeatherStub.url("ok")
    assert_raises(ArgumentError) { WeatherStub.url(:sunny) }
  end

  test "points maps each city by its nearest court and links its hourly forecast" do
    base = WeatherStub.url(:ok)

    COORDINATES.each do |city, coordinates|
      response = get("#{base}/points/#{coordinates}")
      assert_equal "200", response.code
      assert_equal "#{base}/gridpoints/#{city}/hourly", JSON.parse(response.body).dig("properties", "forecastHourly")
    end
    assert_equal "CO", WeatherStub.city_for(39.5297, -104.9386) # Redstone Park
    assert_equal "NJ", WeatherStub.city_for(40.7425, -74.0306)  # Church Square Park
  end

  test "hourly has 192 one-hour periods from 16 Nov 00:00 to 24 Nov 00:00 local at standard offsets" do
    { "CO" => "-07:00", "CA" => "-08:00", "NJ" => "-05:00" }.each do |city, offset|
      periods = JSON.parse(get("#{WeatherStub.url}/gridpoints/#{city}/hourly").body).dig("properties", "periods")

      assert_equal 192, periods.size
      assert_equal "2026-11-16T00:00:00#{offset}", periods.first["startTime"]
      assert_equal "2026-11-24T00:00:00#{offset}", periods.last["endTime"]
      periods.each_cons(2) { |a, b| assert_equal a["endTime"], b["startTime"] }
    end
  end

  test "ok values reproduce comp 04" do
    values = %w[CO CA NJ].to_h do |city|
      period = JSON.parse(get("#{WeatherStub.url}/gridpoints/#{city}/hourly").body).dig("properties", "periods", 0)
      [ city, [ period["temperature"], period["temperatureUnit"], period["windSpeed"], period.dig("probabilityOfPrecipitation", "value") ] ]
    end

    assert_equal({ "CO" => [ 41, "F", "14 mph", 10 ], "CA" => [ 66, "F", "8 mph", 0 ], "NJ" => [ 47, "F", "9 mph", 70 ] }, values)
  end

  test "weather_fail_one fails Hoboken's points only; weather_fail_all fails every city" do
    one = WeatherStub.url(:weather_fail_one)
    all = WeatherStub.url(:weather_fail_all)

    assert_equal "500", get("#{one}/points/#{COORDINATES['NJ']}").code
    assert_equal "200", get("#{one}/points/#{COORDINATES['CO']}").code
    assert_equal "200", get("#{one}/points/#{COORDINATES['CA']}").code
    COORDINATES.each_value { |coordinates| assert_equal "500", get("#{all}/points/#{coordinates}").code }
  end

  test "weather_slow answers points at once and delays forecastHourly by 2 s" do
    base = WeatherStub.url(:weather_slow)

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    points = get("#{base}/points/#{COORDINATES['CO']}")
    points_seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    hourly = get(JSON.parse(points.body).dig("properties", "forecastHourly"))
    hourly_seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    assert_operator points_seconds, :<, 0.5
    assert_operator hourly_seconds, :>=, 2.0
    assert_operator hourly_seconds, :<, 3.0
    assert_equal 41, JSON.parse(hourly.body).dig("properties", "periods", 0, "temperature")
  end

  test "weather_timeout makes points wait 4 s" do
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    response = get("#{WeatherStub.url(:weather_timeout)}/points/#{COORDINATES['CA']}")

    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :>=, 4.0
    assert_equal "200", response.code
  end

  test "__hits counts points and hourly per city on arrival and keeps the last User-Agent" do
    before = hits(:ok)
    get("#{WeatherStub.url}/points/#{COORDINATES['CA']}", user_agent: "first")
    get("#{WeatherStub.url}/gridpoints/CA/hourly", user_agent: "second")
    after = hits(:ok)

    assert_equal before["points"]["CA"] + 1, after["points"]["CA"]
    assert_equal before["hourly"]["CA"] + 1, after["hourly"]["CA"]
    assert_equal before["points"]["CO"], after["points"]["CO"]
    assert_equal "second", after["userAgent"]["CA"]
    assert_equal %w[points hourly userAgent], after.keys
  end
end
