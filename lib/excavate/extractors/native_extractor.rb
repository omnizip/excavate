# frozen_string_literal: true

require "fileutils"

module Excavate
  module Extractors
    # The Rust engine tier (the excavate_ruby gem). Registration is
    # conditional: Excavate::Native.available? calls `enable!` only
    # when the compiled extension is present, so a missing native gem
    # leaves the Ruby extractors untouched.
    class NativeExtractor < Extractor
      MAGICS = %w[gzip xz zip tar cpio xar ole rpm cab seven_zip exe].freeze

      class << self
        # Register over the Ruby extractors for the engine's types.
        # Called from Excavate::Native.available? (load-order free:
        # eager_load_subclasses! materializes this class first).
        def enable!
          handles(*MAGICS.map(&:to_sym))
        end
      end

      def extract(target)
        data = File.binread(@archive)
        files = Excavate::Native.extract(data, ::File.basename(@archive))

        files.each do |path, content|
          out = ::File.join(target, path)
          dir = ::File.dirname(out)
          FileUtils.mkdir_p(dir) unless ::File.directory?(dir)
          ::File.binwrite(out, content)
        end
      rescue ::RuntimeError => e
        # The engine raises for archives it cannot parse; surface as the
        # gem's own error so the flow (and the nested-CAB fallback)
        # behaves exactly like the Ruby extractors.
        raise UnknownArchiveError, "Could not unarchive `#{@archive}`: #{e.message}"
      end
    end
  end
end
