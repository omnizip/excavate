# frozen_string_literal: true

require "fileutils"

module Excavate
  module Extractors
    # The native tier over one Ruby extractor (the omnizip Backends
    # pattern). The registry keeps mapping magic types to the Ruby
    # extractors; `Extractor.resolve` wraps the resolved class in this
    # extractor when the engine is available. The engine takes the
    # first pass; on anything it cannot parse, the Ruby extractor runs
    # — `auto` is never worse than pure Ruby, and a native failure
    # never surfaces unless the Ruby extractor fails the same archive.
    class NativeExtractor < Extractor
      class << self
        # Wrap a resolved Ruby extractor class for one archive.
        def wrap(ruby_class, archive)
          new(ruby_class, archive)
        end

        # Write the engine's `[path, content]` pairs under `target`.
        def write_files(target, files)
          files.each do |path, content|
            write_file(::File.join(target, path), content)
          end
        end

        # Deterministic ASCII-escaped equivalent of `path`: non-ASCII
        # code points become `_<HEX>`. Used only when the filesystem
        # rejects a path (see `write_file`).
        def filesystem_safe_path(path)
          utf8 = path.encode("UTF-8", invalid: :replace, undef: :replace)
          utf8.gsub(/[^\x00-\x7F]/) { |char| format("_%X", char.ord) }
        end

        private

        def write_file(out, content)
          write_under(out, content)
        rescue Errno::EILSEQ
          # macOS rejects some code points its Unicode tables do not
          # know (U+2D26 from a lossy-decoded codepage MSI name); the
          # injective ASCII escape keeps sibling entries distinct.
          write_under(filesystem_safe_path(out), content)
        end

        def write_under(out, content)
          dir = ::File.dirname(out)
          FileUtils.mkdir_p(dir) unless ::File.directory?(dir)
          ::File.binwrite(out, content)
        end
      end

      def initialize(ruby_class, archive)
        @ruby_class = ruby_class
        super(archive)
      end

      def extract(target)
        data = ::File.binread(@archive)
        files = ::Excavate::Native.extract(data, ::File.basename(@archive))
        self.class.write_files(target, files)
      rescue ::RuntimeError
        # The engine raises for archives it cannot parse (formats the
        # crates do not cover yet); the Ruby extractor is the fallback
        # and its own errors are the ones consumers already know.
        @ruby_class.new(@archive).extract(target)
      end
    end
  end
end
