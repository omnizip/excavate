# frozen_string_literal: true

require "excavate"

module FormulaSweep
  # Extracts an archive exactly the way Fontist does (recursive package
  # extraction) and summarises what came out. Files that still look like
  # archives after a "successful" extraction are the signature of a
  # nested archive that Excavate silently skipped.
  class Extractor
    FONT_PATTERN = /\.(ttf|otf|ttc|otc|dfont)\z/i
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
      residuals = []
      Excavate::Archive.new(@archive).files(recursive_packages: true) do |path|
        next unless File.file?(path)

        files << File.basename(path)
        residuals << residual_name(path) if residual?(path)
      end
      fonts = files.grep(FONT_PATTERN)
      Outcome.new(file_count: files.size, font_count: fonts.size,
                  fonts: fonts, residual_archives: residuals)
    end

    private

    def residual?(path)
      ARCHIVE_TYPES.include?(Excavate::FileMagic.detect(path))
    end

    def residual_name(path)
      "#{File.basename(path)} (#{Excavate::FileMagic.detect(path)})"
    end
  end
end
