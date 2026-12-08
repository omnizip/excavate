# frozen_string_literal: true

require "excavate"

module FormulaSweep
  # Extracts an archive exactly the way Fontist does (recursive package
  # extraction) and summarises what came out. Files that still look like
  # archives after a "successful" extraction are the signature of a
  # nested archive that Excavate silently skipped.
  class Extractor
    # Font extensions may carry installer suffixes (MSI File-table keys
    # like ARBSQDTP.TTF_0002_1025), so the extension is matched anywhere
    # in the basename, not only at the end. Web formats count too: SIL
    # zips ship .woff/.woff2 styles alongside the TTFs.
    FONT_PATTERN = /\.(ttf|otf|ttc|otc|dfont|woff2?)/i
    # Cabinets truncate names too (Adobe's FontPack stores
    # adobedevanagari_bolditalic.o), so font signatures count as well.
    FONT_SIGNATURES = ["\x00\x01\x00\x00".b, "OTTO", "ttcf", "true",
                       "wOFF", "wOF2"].freeze
    ARCHIVE_TYPES = %i[
      cab xz gzip tar seven_zip zip ole xar rpm cpio exe
    ].freeze

    Outcome = Struct.new(:file_count, :font_count, :fonts,
                         :residual_archives, keyword_init: true)

    def initialize(archive)
      @archive = archive
    end

    def outcome
      files = []
      fonts = []
      residuals = []
      Excavate::Archive.new(@archive).files(recursive_packages: true) do |path|
        next unless File.file?(path)

        files << File.basename(path)
        fonts << File.basename(path) if font?(path)
        residuals << residual_name(path) if residual?(path)
      end
      Outcome.new(file_count: files.size, font_count: fonts.size,
                  fonts: fonts, residual_archives: residuals)
    end

    private

    def font?(path)
      File.basename(path).match?(FONT_PATTERN) || signed_font?(path)
    end

    def signed_font?(path)
      head = File.read(path, 4, mode: "rb").to_s
      FONT_SIGNATURES.any? { |signature| head.start_with?(signature) }
    end

    def residual?(path)
      type = Excavate::FileMagic.detect(path)
      return false unless ARCHIVE_TYPES.include?(type)

      # A bare PE (MZ magic) is a normal file in installers, not a
      # leftover archive: only count exes that carry an embedded archive.
      return false if type == :exe && !embedded_archive?(path)

      true
    end

    def embedded_archive?(path)
      Omnizip::Formats::SevenZip.search_embedded(path)
    end

    def residual_name(path)
      "#{File.basename(path)} (#{Excavate::FileMagic.detect(path)})"
    end
  end
end
