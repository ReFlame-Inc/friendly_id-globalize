# frozen_string_literal: true

require File.expand_path("lib/friendly_id/globalize/version", __dir__)

Gem::Specification.new do |s|
  s.name          = "friendly_id-globalize"
  s.version       = FriendlyId::Globalize::VERSION
  s.authors       = ["Norman Clarke", "Philip Arndt", "ReFlame Inc."]
  s.email         = ["norman@njclarke.com", "p@arndt.io"]
  s.homepage      = "https://github.com/ReFlame-Inc/friendly_id-globalize"
  s.summary       = "Globalize support for FriendlyId."
  s.description   = "Adds multi-locale Globalize slug and history support to FriendlyId."
  s.license       = "MIT"

  s.metadata = {
    "source_code_uri" => "https://github.com/ReFlame-Inc/friendly_id-globalize",
    "bug_tracker_uri" => "https://github.com/ReFlame-Inc/friendly_id-globalize/issues"
  }

  s.files = Dir.chdir(__dir__) do
    `git ls-files -z`.split("\x0").reject { |f| f.match(%r{\A(?:test|spec|features|gemfiles|\.github)/}) }
  end
  s.require_paths = ["lib"]

  s.required_ruby_version = ">= 4.0"

  s.add_dependency "activerecord", ">= 8.0"
  s.add_dependency "friendly_id", ">= 5.1.0", "< 6.0"
  s.add_dependency "globalize", ">= 7.0"

  s.add_development_dependency "minitest", ">= 5.0"
  s.add_development_dependency "rake"
  s.add_development_dependency "sqlite3"
  s.add_development_dependency "yard"
end
