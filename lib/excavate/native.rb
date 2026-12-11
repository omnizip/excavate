# frozen_string_literal: true

module Excavate
  # The Rust engine tier (the excavate_ruby gem). When present, the
  # extraction registry routes the engine's types through
  # Excavate::Native (native speed); every other type — and every flow
  # without the native gem, on non-CRuby engines, or with
  # EXCAVATE_PURE_RUBY=1 — falls back to the pure-Ruby extractors.
  #
  # The magnus extension defines the Excavate::Native module itself —
  # this file only REOPENS it for the availability probe, so load
  # order never matters.
  module Native
    class << self
      # Whether the Rust engine is loaded and usable. Probed once; the
      # first probe also enables the native registry routing.
      def available?
        return @available unless @available.nil?

        @available = begin
          require "excavate_ruby"
          defined?(Excavate::Native.extract) ? true : false
        rescue LoadError
          false
        end

        Extractors::NativeExtractor.enable! if @available
        @available
      end
    end
  end
end
