# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

RSpec.describe Excavate::Extractors::NativeExtractor do
  describe ".filesystem_safe_path" do
    it "keeps ASCII paths unchanged" do
      expect(described_class.filesystem_safe_path("/a/b/entry.txt"))
        .to eq("/a/b/entry.txt")
    end

    it "escapes non-ASCII code points injectively" do
      escaped = described_class.filesystem_safe_path("x ⴦ 简体 y")

      expect(escaped).to eq("x _2D26 _7B80_4F53 y")
      expect(escaped).to be_ascii_only
    end
  end

  describe ".write_files" do
    it "writes nested entries under the target" do
      Dir.mktmpdir do |dir|
        described_class.write_files(
          dir, [["sub/entry.txt", "one"], ["other.bin", "\x00\xFF".b]]
        )

        expect(File.binread(File.join(dir, "sub/entry.txt"))).to eq("one")
        content = File.binread(File.join(dir, "other.bin"))
        expect(content).to eq("\x00\xFF".b)
      end
    end

    it "escapes paths the filesystem rejects" do
      skip "accepts U+2D26 here" unless RUBY_PLATFORM.include?("darwin")

      Dir.mktmpdir do |dir|
        described_class.write_files(dir, [["x ⴦.txt", "two"]])

        expect(Dir.children(dir)).to eq(["x _2D26.txt"])
        data = File.binread(File.join(dir, "x _2D26.txt"))
        expect(data).to eq("two")
      end
    end
  end
end
