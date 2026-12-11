# frozen_string_literal: true

# The Rust extension targets the CRuby C API through rb_sys/magnus. On
# engines that cannot build it (JRuby, TruffleRuby), or when the
# pure-Ruby backend is requested explicitly, emit a no-op Makefile so
# the source gem installs cleanly — the Ruby excavate gem falls back
# to its pure-Ruby extractors at runtime.
if ENV["EXCAVATE_PURE_RUBY"] == "1" || ENV["EXCAVATE_NATIVE"] == "0" ||
    RUBY_ENGINE != "ruby"
  File.write("Makefile", <<~MAKEFILE)
    all:
    install:
    clean:
  MAKEFILE
  warn "excavate_native: skipping the Rust extension on #{RUBY_ENGINE} " \
       "(pure-Ruby backend will be used)"
  exit 0
end

require "mkmf"
require "rb_sys/mkmf"

create_rust_makefile("excavate/excavate_native") do |r|
  r.profile = ENV.fetch("RB_SYS_CARGO_PROFILE", :dev).to_sym

  if RbConfig::CONFIG["host_os"].include?("darwin")
    r.extra_rustflags = %w[-C link-arg=-Wl,-undefined,dynamic_lookup]
  end

  r.use_stable_api_compiled_fallback = true
  r.force_install_rust_toolchain = false
end
