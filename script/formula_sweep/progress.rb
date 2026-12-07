# frozen_string_literal: true

module FormulaSweep
  # Thread-safe progress reporting to stderr.
  class Progress
    REPORT_EVERY = 10

    def initialize(total)
      @total = total
      @done = 0
      @counts = Hash.new(0)
      @mutex = Mutex.new
      @started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def record(status)
      @mutex.synchronize do
        @done += 1
        @counts[status.to_s] += 1
        warn line if (@done % REPORT_EVERY).zero? || @done == @total
      end
    end

    private

    def line
      format("[%<done>d/%<total>d] ok=%<ok>d loss=%<loss>d " \
             "error=%<error>d timeout=%<timeout>d skipped=%<skip>d " \
             "| %<elapsed>.0fs",
             done: @done, total: @total, ok: @counts["ok"],
             loss: @counts["suspected_loss"], error: @counts["error"],
             timeout: @counts["timeout"], skip: @counts["skipped"],
             elapsed: elapsed)
    end

    def elapsed
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - @started
    end
  end
end
