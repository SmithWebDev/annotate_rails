# frozen_string_literal: true

require_relative "lib/annotate_rails/version"

Gem::Specification.new do |spec|
  spec.name = "annotate_rails"
  spec.version = AnnotateRails::VERSION
  spec.authors = ["SmithWebDev"]
  spec.summary = "Annotate and organize Rails models, routes, controllers, and callbacks."
  spec.description = <<~DESC.strip
    Annotates Rails models with schema information, annotates routes and controllers,
    summarizes ActiveRecord callbacks, and organizes model files into consistent sections.
  DESC
  spec.homepage = "https://github.com/SmithWebDev/annotate_rails"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2.0"

  spec.metadata = {
    "homepage_uri" => spec.homepage,
    "source_code_uri" => "#{spec.homepage}/tree/main",
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir["lib/**/*", "README.md", "LICENSE.txt", "CHANGELOG.md", "CREDITS.md"]
  spec.require_paths = ["lib"]

  spec.add_dependency "activerecord", ">= 7.0"
  spec.add_dependency "activesupport", ">= 7.0"
  spec.add_dependency "annotaterb", "~> 4.26"
  spec.add_dependency "prism", ">= 1.0"
  spec.add_dependency "railties", ">= 7.0"

  spec.add_development_dependency "herb", ">= 0.12"
  spec.add_development_dependency "hirb", ">= 0.7.3"
  spec.add_development_dependency "minitest", ">= 5.0"
  spec.add_development_dependency "rake", ">= 13.0"
  spec.add_development_dependency "sqlite3", ">= 2.0"
  spec.add_development_dependency "view_component", ">= 4.0"
end
