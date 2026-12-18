# frozen_string_literal: true

module Excavate
  # The Rust engine tier: the gem's own native extension
  # (ext/excavate_native, built by rb-sys at install — or precompiled
  # in the platform gems). When present, the extraction registry routes
  # the engine's types through Excavate::Native (native speed); every
  # other type — and every flow without it, on non-CRuby engines, or
  # with EXCAVATE_PURE_RUBY=1 — falls back to the pure-Ruby extractors.
  #
  # The magnus extension defines the Excavate::Native module itself —
  # this file only REOPENS it for the availability probe, so load
  # order never matters.
  module Native
    class << self
      # Whether the Rust engine is loaded and usable. Probed once.
      # EXCAVATE_PURE_RUBY=1 forces the pure-Ruby extractors at
      # runtime, exactly as the build-time gate skips the extension.
      def available?
        return false if ENV["EXCAVATE_PURE_RUBY"] == "1"
        return @available unless @available.nil?

        @available = probe
      end

      # Whether the loaded engine exposes the recursive walker. Older
      # native binaries predate `extract_recursive`; those keep using
      # the per-archive Ruby recursion.
      def recursive_available?
        available? && !defined?(Excavate::Native.extract_recursive).nil?
      end

      private

      def probe
        require_native
        defined?(Excavate::Native.extract) ? true : false
      rescue LoadError
        false
      end

      def require_native
        # Cross-built platform gems stage one binary per Ruby ABI
        # (lib/excavate/<major>.<minor>/excavate_native.so); source
        # installs compile a single binary directly under lib/excavate/.
        abi = RUBY_VERSION.split(".")[0, 2].join(".")
        require "excavate/#{abi}/excavate_native"
      rescue LoadError
        require "excavate/excavate_native"
      end
    end
  end
end
