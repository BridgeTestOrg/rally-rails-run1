require "test_helper"
require "timeout"

# Simultaneous sign-ups with one email store one row (RRL-6, AC-7). Separate
# processes hold separate SQLite connections, so this exercises the unique
# index, not Ruby's thread scheduling.
class WaitlistEntryConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  PROCESSES = 12
  WAIT_SECONDS = 30
  INSTANT = Time.iso8601(RALLY_COMP_NOW)

  setup { WaitlistEntry.delete_all }
  teardown { WaitlistEntry.delete_all }

  test "concurrent joins with the same email store exactly one row and one :joined" do
    skip "fork is not available on this platform" unless Process.respond_to?(:fork)

    config = ActiveRecord::Base.connection_db_config
    barrier_read, barrier_write = IO.pipe
    results_read, results_write = IO.pipe
    pids = []

    ActiveRecord::Base.connection_handler.clear_all_connections!(:all)

    begin
      PROCESSES.times do |index|
        pids << fork do
          status = 1
          begin
            barrier_write.close
            results_read.close
            ActiveRecord::Base.establish_connection(config)
            barrier_read.read # returns when the parent closes the write end

            result = WaitlistEntry.join(email: "Same@Example.com", city: WaitlistEntry::CITIES[index % 3], level: "new", instant: INSTANT)
            results_write.puts(result[:kind])
            status = 0
          rescue Exception => e # rubocop:disable Lint/RescueException
            results_write.puts("error:#{e.class.name}")
          ensure
            results_write.close
            exit!(status)
          end
        end
      end

      barrier_read.close
      results_write.close
      barrier_write.close # release every child at once

      results = Timeout.timeout(WAIT_SECONDS) { results_read.read.split("\n") }
      statuses = Timeout.timeout(WAIT_SECONDS) { pids.map { |pid| Process.wait2(pid).last } }
      pids.clear

      assert_equal PROCESSES, results.size, results.inspect
      assert statuses.all?(&:success?), results.inspect
      assert_equal 1, results.count("joined"), results.inspect
      assert_equal PROCESSES - 1, results.count("duplicate"), results.inspect
    ensure
      pids.each do |pid|
        Process.kill(:KILL, pid)
      rescue Errno::ESRCH
        nil
      end
      pids.each do |pid|
        Process.wait(pid)
      rescue Errno::ECHILD
        nil
      end
      [ barrier_read, barrier_write, results_read, results_write ].each { |io| io.close unless io.closed? }
      ActiveRecord::Base.establish_connection(config)
    end

    assert_equal 1, WaitlistEntry.count
    assert_equal "same@example.com", WaitlistEntry.sole.email
  end
end
