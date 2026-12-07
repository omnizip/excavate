# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require_relative "../../../script/formula_sweep/formula_index"

RSpec.describe FormulaSweep::FormulaIndex do
  subject(:index) { described_class.new(formulas_dir) }

  let(:formulas_dir) do
    Dir.mktmpdir("formula-index").tap do |dir|
      File.write(File.join(dir, "arabic.yml"), formula + collection)
    end
  end

  let(:formula) do
    <<~YAML
      resources:
        Arabic.exe:
          urls:
          - https://example.com/Arabic.exe
          sha256: #{sha}
      fonts:
      - name: Arabic Typesetting
        styles:
        - family_name: Arabic Typesetting
          type: Regular
          font: arabtype.ttf
          source_font: ARABTYPE.TTF_0002_1025
    YAML
  end

  let(:collection) { "" }

  let(:sha) { "a" * 64 }

  after { FileUtils.remove_entry(formulas_dir) }

  it "lists the published font name and its internal source name" do
    resource = index.resources.first

    expect(resource.expected_fonts)
      .to contain_exactly("arabtype.ttf", "ARABTYPE.TTF_0002_1025")
  end

  it "is satisfied by the installer's internal source name alone" do
    resource = index.resources.first

    expect(resource.missing_fonts(["ARABTYPE.TTF_0002_1025"])).to be_empty
  end

  it "reports the published name when neither side is extracted" do
    resource = index.resources.first

    expect(resource.missing_fonts([])).to eq(["arabtype.ttf"])
    expect(resource.missing_fonts(["unrelated.ttf"])).to eq(["arabtype.ttf"])
  end

  context "with a font collection" do
    let(:collection) do
      <<~YAML
        font_collections:
        - filename: HGRGE.ttc
          source_filename: HGRGE.TTC_1041
          fonts:
          - name: HGGothicE
      YAML
    end

    it "maps the collection through its source_filename" do
      resource = index.resources.first

      expect(resource.missing_fonts(%w[ARABTYPE.TTF_0002_1025 HGRGE.TTC_1041]))
        .to be_empty
      expect(resource.missing_fonts(["ARABTYPE.TTF_0002_1025"]))
        .to eq(["HGRGE.ttc"])
    end
  end
end
