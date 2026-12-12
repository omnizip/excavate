# frozen_string_literal: true

# The Rust extension targets the CRuby C API through rb_sys/magnus. On
# engines that cannot build it (JRuby, TruffleRuby), when the pure-Ruby
# backend is requested explicitly, or when no Rust toolchain is
# present, emit a no-op Makefile so the source gem installs cleanly —
# the Ruby excavate gem falls back to its pure-Ruby extractors at
# runtime. The toolchain check matters for platforms the cross-gem
# matrix does not precompile (arm-linux, musl): without it, `gem
# install` fails on machines that never asked for a compiler.
def write_noop_makefile!(reason)
  File.write("Makefile", <<~MAKEFILE)
    all:
    install:
    clean:
  MAKEFILE
  warn "excavate_native: skipping the Rust extension (#{reason}) " \
       "(pure-Ruby backend will be used)"
  exit 0
end

write_noop_makefile!("EXCAVATE_PURE_RUBY=1") if ENV["EXCAVATE_PURE_RUBY"] == "1"
write_noop_makefile!("EXCAVATE_NATIVE=0") if ENV["EXCAVATE_NATIVE"] == "0"
write_noop_makefile!(RUBY_ENGINE) if RUBY_ENGINE != "ruby"

require "mkmf"

# A missing toolchain is an install-time fallback, not an error:
# EXCAVATE_NATIVE=1 forces a build attempt where the extension is
# required.
unless ENV["EXCAVATE_NATIVE"] == "1" || find_executable("cargo")
  write_noop_makefile!("no cargo on PATH")
end

require "rb_sys/mkmf"

create_rust_makefile("excavate/excavate_native") do |r|
  r.profile = ENV.fetch("RB_SYS_CARGO_PROFILE", :dev).to_sym

  if RbConfig::CONFIG["host_os"].include?("darwin")
    r.extra_rustflags = %w[-C link-arg=-Wl,-undefined,dynamic_lookup]
  end

  r.use_stable_api_compiled_fallback = true
  r.force_install_rust_toolchain = false
end
