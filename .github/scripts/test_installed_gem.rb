#!/usr/bin/env ruby
# frozen_string_literal: true

# Smoke test for an installed excavate gem — runs AFTER `gem install`,
# never against the source tree. The native engine is a hard
# requirement on the platform gems: the whole product is the Rust
# read path.

require "fileutils"
require "tmpdir"

def pass(msg)
  puts "  PASS: #{msg}"
end

def fail(msg)
  puts "  FAIL: #{msg}"
  exit 1
end

puts "Test 1: Loading excavate..."
begin
  require "excavate"
  pass "loaded excavate #{Excavate::VERSION}"
rescue LoadError => e
  fail "could not load excavate: #{e.message}"
end

puts "Test 2: Native extension availability..."
fail "Excavate::Native is not available — the engine did not load" unless Excavate::Native.available?

pass "native engine available"

puts "Test 3: zip round trip through the native tier..."
begin
  Dir.mktmpdir do |dir|
    entries = %w[a.txt sub/b.txt]
    entries.each do |rel|
      path = File.join(dir, rel)
      FileUtils.mkdir_p(File.dirname(path))
      File.binwrite(path, "excavate smoke: #{rel}\n" * 4)
    end

    zip_path = File.join(dir, "smoke.zip")
    require "omnizip"
    Omnizip::Zip::File.create(zip_path) do |zip|
      entries.each { |rel| zip.add(rel, File.join(dir, rel)) }
      zip.commit
    end

    Dir.mktmpdir do |out|
      Excavate::Archive.new(zip_path).extract(out)
      entries.each do |rel|
        expected = File.binread(File.join(dir, rel))
        actual = File.binread(File.join(out, rel))
        fail "content mismatch for #{rel}" unless actual == expected
      end
      pass "zip extracted byte-identical through the native tier"
    end
  end
rescue StandardError => e
  fail "#{e.class}: #{e.message}"
end

puts "Test 4: Error contract..."
begin
  Dir.mktmpdir do |dir|
    bad = File.join(dir, "bad.zip")
    File.binwrite(bad, "not an archive at all")
    Dir.mktmpdir do |out|
      Excavate::Archive.new(bad).extract(out)
      fail "extracting garbage did not raise"
    rescue Excavate::UnknownArchiveError
      pass "garbage input raises Excavate::UnknownArchiveError"
    end
  end
rescue StandardError => e
  fail "#{e.class}: #{e.message}"
end

puts ""
puts "All tests passed!"
exit 0
