require "json"
require "puma"
require "puma/server"
require "puma/log_writer"

# A dependency-free local stand-in for the weather service, on an in-process
# Puma server bound to 127.0.0.1 on a free port. It boots once per test process
# (parallel workers each get their own).
#
# Foundation provides only GET /healthz (200), WeatherStub.url and
# WeatherStub.request_count; every other request gets a JSON 404. The Courts &
# weather ticket (RRL-3) adds the NWS-shaped routes and scenarios.
module WeatherStub
  JSON_HEADERS = { "content-type" => "application/json" }.freeze

  class App
    def call(env)
      WeatherStub.record_request

      if env["REQUEST_METHOD"] == "GET" && env["PATH_INFO"] == "/healthz"
        [ 200, JSON_HEADERS.dup, [ JSON.generate(status: "ok") ] ]
      else
        [ 404, JSON_HEADERS.dup, [ JSON.generate(error: "not_found", path: env["PATH_INFO"]) ] ]
      end
    end
  end

  @lock = Monitor.new
  @request_count = 0

  class << self
    # Base URL of the running stub, e.g. "http://127.0.0.1:54321".
    def url
      boot
      @url
    end

    def request_count
      @lock.synchronize { @request_count }
    end

    def record_request
      @lock.synchronize { @request_count += 1 }
    end

    private
      def boot
        @lock.synchronize do
          return if @server && @pid == Process.pid

          server = Puma::Server.new(App.new, nil, min_threads: 0, max_threads: 16, log_writer: Puma::LogWriter.null)
          port = server.add_tcp_listener("127.0.0.1", 0).addr[1]
          server.run
          @server = server
          @pid = Process.pid
          @request_count = 0
          @url = "http://127.0.0.1:#{port}"
        end
      end
  end
end
