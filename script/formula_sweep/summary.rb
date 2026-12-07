# frozen_string_literal: true

module FormulaSweep
  # Aggregates sweep rows for the final JSON/CSV report.
  class Summary
    COLUMNS = %w[key formula resource status category reason error_class
                 error_message urls sha256 file_count font_count
                 expected_fonts missing_expected residual_archives bytes
                 duration_s checked_at].freeze

    def initialize(rows, meta = {})
      @rows = rows
      @meta = meta
    end

    def columns
      COLUMNS
    end

    def to_h
      {
        "meta" => @meta,
        "totals" => totals,
        "by_status" => count_by("status"),
        "by_category" => count_by("category"),
        "by_reason" => count_by("reason"),
        "failures" => failures,
        "residual_archives" => residual_archives,
      }
    end

    private

    def residual_archives
      @rows.select { |row| (row["residual_archives"] || []).any? }
        .map { |row| row.slice("key", "residual_archives") }
    end

    def totals
      { "resources" => @rows.size,
        "formulas" => @rows.map { |row| row["formula"] }.uniq.size,
        "files" => sum("file_count"), "fonts" => sum("font_count"),
        "bytes" => sum("bytes"),
        "duration_s" => @rows.sum { |row| row["duration_s"].to_f }.round(2) }
    end

    def count_by(field)
      @rows.group_by { |row| row[field] }.transform_values(&:size)
    end

    def sum(field)
      @rows.sum { |row| row[field].to_i }
    end

    def failures
      failed = @rows.reject { |row| row["status"] == "ok" }
      failed.map { |row| row.slice(*COLUMNS) }
    end
  end
end
