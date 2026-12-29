# frozen_string_literal: true

require "rake/testtask"

Rake::TestTask.new do |task|
  task.libs << "test"
  task.test_files = FileList["test/**/*_test.rb"]
  task.warning = false
end

task default: :test

namespace :annotate_rails do
  desc "Fail when a newer annotaterb release is outside the gemspec constraint"
  task :upstream_check do
    require "json"
    require "net/http"
    require "uri"

    spec = Gem::Specification.load(File.expand_path("annotate_rails.gemspec", __dir__))
    dependency = spec.dependencies.find { |dep| dep.name == "annotaterb" }
    latest = JSON.parse(Net::HTTP.get(URI("https://rubygems.org/api/v1/gems/annotaterb.json")))["version"]
    latest_version = Gem::Version.new(latest)

    puts "annotaterb latest: #{latest}"
    puts "gemspec constraint: #{dependency.requirement}"

    unless dependency.requirement.satisfied_by?(latest_version)
      abort "annotaterb #{latest} is outside #{dependency.requirement}; update the gemspec and run the suite"
    end
  end
end
