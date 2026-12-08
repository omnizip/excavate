# frozen_string_literal: true

require "spec_helper"
require "omnizip"
require "tmpdir"
require_relative "../../../script/formula_sweep/extractor"

RSpec.describe FormulaSweep::Extractor, :aggregate_failures do
  it "counts a bare font file that Excavate passes through unchanged" do
    Dir.mktmpdir("formula-extractor") do |dir|
      path = File.join(dir, "I.Ming-8.10.ttf")
      File.binwrite(path, "\x00\x01\x00\x00not-really-a-font".b)

      outcome = described_class.new(path).outcome

      expect(outcome.file_count).to eq(1)
      expect(outcome.fonts).to eq(["I.Ming-8.10.ttf"])
      expect(outcome.residual_archives).to be_empty
    end
  end

  it "counts macOS data-fork fonts (.dfont)" do
    Dir.mktmpdir("formula-extractor") do |dir|
      path = File.join(dir, "Charcoal.dfont")
      File.binwrite(path, "\x00\x01\x00\x00not-really-a-font".b)

      expect(described_class.new(path).outcome.fonts).to eq(["Charcoal.dfont"])
    end
  end

  it "counts a font whose cabinet name lost its extension" do
    Dir.mktmpdir("formula-extractor") do |dir|
      path = File.join(dir, "adobedevanagari_bolditalic.o")
      File.binwrite(path, "\x00\x01\x00\x00not-really-a-font".b)

      outcome = described_class.new(path).outcome

      expect(outcome.fonts).to eq(["adobedevanagari_bolditalic.o"])
    end
  end

  it "does not count a non-font file with a font-like prefix" do
    Dir.mktmpdir("formula-extractor") do |dir|
      path = File.join(dir, "mapping.tbl")
      File.binwrite(path, "just a table")

      expect(described_class.new(path).outcome.fonts).to be_empty
    end
  end

  it "counts web font formats" do
    Dir.mktmpdir("formula-extractor") do |dir|
      zip_path = File.join(dir, "sil.zip")
      writer = Omnizip::Formats::Zip::Writer.new(zip_path)
      writer.add_data("web/Andika-Bold.woff2", "wOF2")
      writer.add_data("web/Andika-Bold.woff", "wOFF")
      writer.write

      expect(described_class.new(zip_path).outcome.fonts)
        .to contain_exactly("Andika-Bold.woff2", "Andika-Bold.woff")
    end
  end

  it "counts fonts carrying MSI internal-name suffixes" do
    Dir.mktmpdir("formula-extractor") do |dir|
      zip_path = File.join(dir, "langpack.exe")
      writer = Omnizip::Formats::Zip::Writer.new(zip_path)
      writer.add_data("ARBSQDTP.TTF_0002_1025",
                      Array.new(16, 0x00).pack("C*"))
      writer.write

      outcome = described_class.new(zip_path).outcome

      expect(outcome.fonts).to eq(["ARBSQDTP.TTF_0002_1025"])
    end
  end

  it "does not count a bare PE file as a leftover archive" do
    Dir.mktmpdir("formula-extractor") do |dir|
      zip_path = File.join(dir, "installer.zip")
      writer = Omnizip::Formats::Zip::Writer.new(zip_path)
      writer.add_data("helper.dll", "MZ#{Array.new(64, 0x00).pack('C*')}")
      writer.write

      outcome = described_class.new(zip_path).outcome

      expect(outcome.file_count).to eq(1)
      expect(outcome.residual_archives).to be_empty
    end
  end
end
