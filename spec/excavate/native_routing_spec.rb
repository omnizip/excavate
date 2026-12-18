# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

RSpec.describe Excavate::Native do
  let(:archives) { File.expand_path("../examples/archives", __dir__) }

  # The pure-Ruby path, bypassing the tier switch, for comparison.
  def ruby_extract(archive, target, recursive: false)
    ENV["EXCAVATE_PURE_RUBY"] = "1"
    Excavate::Archive.new(archive).extract(
      target, recursive_packages: recursive
    )
  ensure
    ENV.delete("EXCAVATE_PURE_RUBY")
  end

  def routed_extract(archive, target, recursive: false)
    Excavate::Archive.new(archive).extract(
      target, recursive_packages: recursive
    )
  end

  def rel_paths(dir)
    Dir.glob(File.join(dir, "**", "*")).map { |f| f.delete_prefix(dir) }
  end

  it "probes availability without raising" do
    expect { described_class.available? }.not_to raise_error
  end

  it "routes extraction through the native tier when present" do
    skip "the native extension is not built" unless described_class.available?

    %w[fonts.zip fonts.tar.gz fonts.cab].each do |name|
      archive = File.join(archives, name)
      Dir.mktmpdir do |routed_dir|
        Dir.mktmpdir do |ruby_dir|
          routed_extract(archive, routed_dir)
          ruby_extract(archive, ruby_dir)
          expect(rel_paths(routed_dir)).to eq(rel_paths(ruby_dir))
        end
      end
    end
  end

  it "routes recursive extraction through the native tier when present" do
    skip "the native extension is not built" unless described_class.available?
    unless described_class.recursive_available?
      skip "the native extension lacks extract_recursive"
    end

    %w[multi_nested.zip fonts.tar.gz].each do |name|
      archive = File.join(archives, name)
      Dir.mktmpdir do |routed_dir|
        Dir.mktmpdir do |ruby_dir|
          routed_extract(archive, routed_dir, recursive: true)
          ruby_extract(archive, ruby_dir, recursive: true)
          expect(rel_paths(routed_dir).sort).to eq(rel_paths(ruby_dir).sort)
        end
      end
    end
  end

  it "keeps the registry on the Ruby extractors" do
    # The tier switch wraps at resolve time; the registry itself stays
    # the Ruby class map regardless of the engine's presence.
    expect(Excavate::Extractors::Extractor.for_magic_type(:zip))
      .to eq(Excavate::Extractors::ZipExtractor)
  end
end
