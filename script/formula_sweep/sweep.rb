#!/usr/bin/env ruby
# frozen_string_literal: true

require "optparse"

require "excavate"

require_relative "formula_index"
require_relative "result_store"
require_relative "runner"

FLAGS = [
  ["--formulas-dir DIR", String, "Fontist formulas checkout", :formulas_dir],
  ["--cache-dir DIR", String, "Verified archive cache", :cache_dir],
  ["--output-dir DIR", String, "Checkpoint/report directory", :output_dir],
  ["--jobs N", Integer, "Concurrent workers (default 4)", :jobs],
  ["--timeout SECONDS", Float, "Per-archive timeout (default 900)", :timeout],
  ["--select REGEX", String, "Only resources whose key matches", :select],
  ["--limit N", Integer, "Process at most N pending resources", :limit],
  ["--[no-]resume", nil, "Skip keys already in results.jsonl", :resume],
  ["--list", nil, "List pending archive resources and exit", :list],
].freeze

options = {
  formulas_dir: "/tmp/fontist-formulas/Formulas",
  cache_dir: "/tmp/excavate-sweep-cache",
  output_dir: "/tmp/excavate-sweep",
  jobs: 4,
  timeout: 900,
  resume: true,
  list: false,
}

OptionParser.new do |parser|
  parser.banner = "Usage: bundle exec ruby script/formula_sweep/sweep.rb"
  FLAGS.each do |flag, type, description, key|
    parser.on(flag, *[type].compact, description) do |value|
      options[key] = value
    end
  end
end.parse!

if options[:list]
  index = FormulaSweep::FormulaIndex.new(options[:formulas_dir])
  index.resources.each do |resource|
    puts "#{resource.key}\t#{resource.sha256.first}"
  end
  warn "archive resources: #{index.resources.size}; " \
       "skipped sources: #{index.skipped_counts.inspect}"
  exit
end

runner = FormulaSweep::Runner.new(
  formulas_dir: options[:formulas_dir], cache_dir: options[:cache_dir],
  output_dir: options[:output_dir], jobs: options[:jobs],
  timeout: options[:timeout]
)
rows = runner.run(select: options[:select], limit: options[:limit],
                  resume: options[:resume])
summary = File.join(options[:output_dir],
                    FormulaSweep::ResultStore::SUMMARY_FILE)
statuses = rows.group_by { |row| row["status"] }.transform_values(&:size)
puts "sweep finished: #{rows.size} results; statuses=#{statuses.inspect}"
puts "summary: #{summary}"
