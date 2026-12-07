# frozen_string_literal: true

require "fileutils"
require "time"
require "timeout"

require_relative "extractor"
require_relative "fetcher"
require_relative "formula_index"
require_relative "progress"
require_relative "result_store"

module FormulaSweep
  # Fetch and extract every pending archive resource with bounded
  # concurrency, a per-archive timeout, and a resumable checkpoint.
  class Runner
    EMPTY_COUNTS = { "file_count" => 0, "font_count" => 0, "fonts" => [],
                     "missing_expected" => [],
                     "residual_archives" => [] }.freeze

    def initialize(formulas_dir:, cache_dir:, output_dir:, jobs: 4,
                   timeout: 900)
      @formulas_dir = formulas_dir
      @cache_dir = cache_dir
      @index = FormulaIndex.new(formulas_dir)
      @fetcher = Fetcher.new(cache_dir: cache_dir)
      @store = ResultStore.new(output_dir)
      @jobs = jobs
      @timeout = timeout
      @locks = Hash.new { |hash, key| hash[key] = Mutex.new }
      @locks_mutex = Mutex.new
    end

    def run(select: nil, limit: nil, resume: true)
      FileUtils.mkdir_p(@store.output_dir)
      resources = pending(select, limit, resume)
      progress = Progress.new(resources.size)
      process_all(resources, progress) unless resources.empty?
      @store.write_summary(@store.rows, meta(resources.size))
      @store.rows
    end

    private

    def pending(select, limit, resume)
      done = resume ? @store.completed_keys : []
      list = @index.resources.reject { |resource| done.include?(resource.key) }
      list = select_matching(list, select)
      limit ? list.first(limit) : list
    end

    def select_matching(list, select)
      return list unless select

      pattern = Regexp.new(select)
      list.select { |item| item.key.match?(pattern) }
    end

    def process_all(resources, progress)
      queue = resources.each_with_object(Queue.new) { |item, q| q << item }
      Array.new(@jobs) { Thread.new { drain(queue, progress) } }.each(&:join)
    end

    def drain(queue, progress)
      while (resource = pop(queue))
        process(resource, progress)
      end
    end

    def pop(queue)
      queue.pop(true)
    rescue ThreadError
      nil
    end

    def process(resource, progress)
      started = clock
      row = build_row(resource, *timed(resource), started)
      record(row, progress)
    rescue Timeout::Error => e
      record(error_row(resource, "timeout", "timeout", e, clock - started),
             progress)
    rescue StandardError, NoMemoryError, SystemStackError => e
      error = error_row(resource, "error", "extraction_error", e,
                        clock - started)
      record(error, progress)
    end

    def record(row, progress)
      @store.append(row)
      progress.record(row["status"])
    end

    def timed(resource)
      Timeout.timeout(@timeout, Timeout::Error, timeout_message) do
        result = fetch(resource)
        [outcome_for(result), result]
      end
    end

    def timeout_message
      "timed out after #{@timeout}s"
    end

    def outcome_for(result)
      return nil unless result.path && !result.skipped

      Extractor.new(result.path).outcome
    end

    # Fetches are serialised per checksum so a concurrent duplicate cannot
    # remove a cache file that another worker is already extracting.
    def fetch(resource)
      lock = @locks_mutex.synchronize { @locks[resource.sha256.first] }
      lock.synchronize { @fetcher.fetch(resource_hash(resource)) }
    end

    def resource_hash(resource)
      { "urls" => resource.urls, "sha256" => resource.sha256,
        "file_size" => resource.file_size, "name" => resource.name }
    end

    def build_row(resource, outcome, fetch, started)
      base = base_row(resource, fetch, started)
      return missing_checksum_row(base, fetch) if fetch.errors.key?(:sha256)
      return skipped_row(base) if fetch.skipped
      return fetch_failed_row(base, fetch) unless fetch.path

      merge_outcome(base, resource, outcome)
    end

    def missing_checksum_row(base, fetch)
      base.merge("status" => "skipped", "category" => "missing_sha256",
                 "error_message" => fetch.errors[:sha256])
    end

    def skipped_row(base)
      base.merge("status" => "skipped", "category" => "skipped_source")
    end

    def fetch_failed_row(base, fetch)
      base.merge("status" => "error", "category" => "fetch_failed",
                 "error_message" => fetch_errors(fetch))
    end

    def fetch_errors(fetch)
      text = fetch.errors.map { |url, message| "#{url}: #{message}" }
      text.join(" | ")[0, 4000]
    end

    def base_row(resource, fetch, started)
      resource_fields(resource).merge(EMPTY_COUNTS)
        .merge(timing_fields(started))
        .merge("bytes" => fetch.path ? File.size(fetch.path) : 0)
    end

    def resource_fields(resource)
      { "key" => resource.key, "formula" => resource.formula,
        "formula_name" => resource.formula_name, "resource" => resource.name,
        "urls" => resource.urls, "sha256" => resource.sha256,
        "file_size" => resource.file_size,
        "expected_fonts" => resource.expected_fonts }
    end

    def timing_fields(started)
      { "checked_at" => Time.now.utc.iso8601,
        "duration_s" => (clock - started).round(3),
        "status" => "ok", "category" => nil, "reason" => nil,
        "error_class" => nil, "error_message" => nil }
    end

    def merge_outcome(base, resource, outcome)
      status, reason = classify(resource, outcome)
      base.merge(
        "status" => status,
        "category" => status == "ok" ? nil : "suspected_silent_loss",
        "reason" => reason,
        "file_count" => outcome.file_count,
        "font_count" => outcome.font_count,
        "fonts" => outcome.fonts,
        "missing_expected" => missing_fonts(resource, outcome),
        "residual_archives" => outcome.residual_archives,
      )
    end

    def classify(resource, outcome)
      reason = loss_reason(resource, outcome)
      [reason ? "suspected_loss" : "ok", reason]
    end

    def loss_reason(resource, outcome)
      return "no_files" if outcome.file_count.zero?
      return "missing_expected_fonts" if missing_fonts(resource, outcome).any?
      if outcome.font_count.zero? && resource.expected_fonts.any?
        return "no_fonts"
      end

      # Residual files that merely look like archives (PE DLLs inside
      # self-extracting installers, for instance) are recorded in the row
      # and reported by the summary, but they are only a loss when an
      # expected font is actually missing.
      nil
    end

    def missing_fonts(resource, outcome)
      return [] unless resource.sibling_count == 1

      found = outcome.fonts.map(&:downcase)
      resource.expected_fonts.reject { |font| found.include?(font.downcase) }
    end

    def error_row(resource, status, category, error, elapsed)
      resource_fields(resource).merge(EMPTY_COUNTS).merge(
        "status" => status, "category" => category,
        "duration_s" => elapsed.round(3)
      ).merge(error_fields(error, status))
    end

    def error_fields(error, status)
      { "checked_at" => Time.now.utc.iso8601,
        "reason" => status == "timeout" ? "exceeded #{@timeout}s" : nil,
        "error_class" => error.class.name,
        "error_message" => error.message.to_s[0, 2000],
        "backtrace" => Array(error.backtrace).first(10), "bytes" => 0 }
    end

    def meta(pending_count)
      { "formulas_dir" => @formulas_dir, "cache_dir" => @cache_dir,
        "jobs" => @jobs, "timeout" => @timeout, "pending" => pending_count,
        "generated_at" => Time.now.utc.iso8601,
        "excavate" => Excavate::VERSION,
        "omnizip" => Gem.loaded_specs["omnizip"]&.version.to_s,
        "cabriolet" => Gem.loaded_specs["cabriolet"]&.version.to_s,
        "formula_errors" => @index.errors,
        "skipped_sources" => @index.skipped_counts }
    end

    def clock
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
