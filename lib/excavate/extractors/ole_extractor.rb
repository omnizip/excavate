# frozen_string_literal: true

require "omnizip"

module Excavate
  module Extractors
    # Extractor for OLE compound documents (MSI, DOC, XLS, PPT, etc.)
    #
    # MSI packages share the OLE magic bytes but cannot be served by a
    # raw stream dump: their directory names use Windows Installer's
    # compressed encoding, so the dump produces unusable `______` names,
    # and fonts/files compressed into Media cabinets are never
    # decompressed. When the document parses as an MSI database and
    # yields files, Omnizip's MSI reader (File/Media tables + embedded
    # cabinets) is used instead; everything else keeps the raw dump.
    class OleExtractor < Extractor
      handles :ole

      def extract(target)
        return if msi_extract(target)

        do_extract(target)
        rename_archives(target)
      end

      private

      # True when the document parses as an MSI database and yields at
      # least one file. MSIs with an empty File table (content only in
      # raw streams) and non-MSI OLE documents fall back to the dump.
      #
      # The cabinet's name for each file (its File-table key) is linked
      # next to the installed name: Fontist formulas were built against
      # the raw-cabinet extraction and look fonts up by that key.
      def msi_extract(target)
        Omnizip::Formats::Msi.extract(@archive, target, key_aliases: true).any?
      rescue StandardError
        false
      end

      def do_extract(target)
        reset_filename_lookup

        Omnizip::Formats::Ole.open(@archive) do |ole|
          children(ole).each do |entry|
            next if ole.directory?(entry)

            path = File.join(target, prepare_filename(entry))
            FileUtils.mkdir_p(File.dirname(path))
            content = ole.read(entry)
            File.write(path, content, mode: "wb") if content
          end
        end
      end

      def children(ole)
        ole.list("/")
      end

      def reset_filename_lookup
        @file_lookup = {}
      end

      def prepare_filename(file)
        filename = sanitize_filename(file)

        @file_lookup[filename] ||= 0
        @file_lookup[filename] += 1
        filename += @file_lookup[filename].to_s if @file_lookup[filename] > 1

        filename
      end

      def sanitize_filename(filename)
        filename.strip.tap do |name|
          # NOTE: File.basename doesn't work right with Windows paths on Unix
          # get only the filename, not the whole path
          name.gsub!(/^.*(\\|\/)/, "")

          # Strip out the non-ascii character
          name.gsub!(/[^0-9A-Za-z.-]/, "_")
        end
      end

      def rename_archives(target)
        Dir.glob(File.join(target, "**", "*")).each do |file|
          next unless File.file?(file)

          FileUtils.mv(file, "#{file}.cab") if cab?(file)
        end
      end

      def cab?(file)
        FileMagic.detect(file) == :cab
      end
    end
  end
end
