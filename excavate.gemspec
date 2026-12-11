# frozen_string_literal: true

require_relative "lib/excavate/version"

Gem::Specification.new do |spec|
  spec.name          = "excavate"
  spec.version       = Excavate::VERSION
  spec.authors       = ["Ribose Inc."]
  spec.email         = ["open.source@ribose.com"]

  spec.summary       = "Extract nested archives with a single command, accelerated by a Rust native extension."
  spec.description   = <<~DESC
    Extract nested archives with a single command. Part of the Omnizip suite.
    On CRuby the supported archive types run on a Rust native extension
    (precompiled per platform, or compiled at install via rb-sys); every
    other engine — and EXCAVATE_PURE_RUBY=1 — falls back to the
    pure-Ruby extractors.
  DESC
  spec.homepage      = "https://github.com/omnizip/excavate"
  spec.license       = "BSD-3-Clause"
  spec.required_ruby_version = Gem::Requirement.new(">= 2.7.0")

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/omnizip/excavate"
  spec.metadata["changelog_uri"] = "https://github.com/omnizip/excavite/releases"
  spec.metadata["documentation_uri"] = "https://omnizip.github.io/excavate"

  # The Rust extension (rb-sys/magnus) defines Excavate::Native.
  spec.extensions = ["ext/excavate_native/extconf.rb"]

  # Specify which files should be added to the gem when it is released.
  # The `git ls-files -z` loads the files in the RubyGem that have been added into git.
  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    `git ls-files -z`.split("\x0").reject do |f|
      f.match(%r{\A(?:test|spec|features|bin|script)/})
    end
  end
  # Compiled artifacts never ship in the source gem: rake-compiler
  # stages the extension into the platform gems.
  spec.files.reject! { |f| f =~ /\.(dll|so|dylib|lib|bundle)\Z/ }
  spec.bindir        = "exe"
  spec.executables   = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  # 0.3.4 fixes the LZX decoder's end-of-stream over-read: the last file
  # of every LZX folder in a cabinet failed after a complete decode, so
  # MSI-backed formulas silently lost one file each.
  spec.add_dependency "cabriolet", "~> 0.3.4"
  # The load-order fix in 29a1192 (require the omnizip entry point rather
  # than reaching into omnizip/formats/cpio) only works against omnizip
  # 0.3.10+, where the per-format register! side effects were removed. The
  # line moved to 0.4 so excavate tracks the current omnizip line. 0.4.17
  # adds the MSI File-table key aliases the OLE extractor relies on.
  spec.add_dependency "omnizip", "~> 0.4.17"
  # Build/runtime dependency of the native extension (extconf requires
  # rb_sys/mkmf at source-gem install time).
  spec.add_dependency "rb_sys", "~> 0.9.130"
  spec.add_dependency "thor", "~> 1.5.0"

  spec.metadata["rubygems_mfa_required"] = "true"
end
