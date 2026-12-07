# frozen_string_literal: true

require "csv"
require "json"

require_relative "summary"

module FormulaSweep
  # Append-only checkpoint plus final JSON/CSV reports, both kept outside
  # the repository (the sweep writes under /tmp only).
  class ResultStore
    RESULTS_FILE = "results.jsonl"
    SUMMARY_FILE = "summary.json"
    CSV_FILE = "results.csv"

    attr_reader :output_dir

    def initialize(output_dir)
      @output_dir = output_dir
      @mutex = Mutex.new
    end

    def append(row)
      @mutex.synchronize do
        File.open(results_path, "a") do |file|
          file.puts(JSON.generate(row))
          file.flush
        end
      end
    end

    def completed_keys
      rows.filter_map { |row| row["key"] }.uniq
    end

    def rows
      return [] unless File.exist?(results_path)

      File.foreach(results_path).filter_map do |line|
        JSON.parse(line)
      rescue JSON::ParserError
        nil
      end
    end

    def write_summary(rows, meta)
      summary = Summary.new(rows, meta)
      File.write(File.join(@output_dir, SUMMARY_FILE), page(summary))
      write_csv(rows, summary.columns)
    end

    private

    def page(summary)
      JSON.pretty_generate(summary.to_h)
    end

    def results_path
      File.join(@output_dir, RESULTS_FILE)
    end

    def write_csv(rows, columns)
      CSV.open(File.join(@output_dir, CSV_FILE), "w") do |csv|
        csv << columns
        rows.each { |row| csv << columns.map { |column| row[column] } }
      end
    end
  end
end
