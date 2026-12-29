# frozen_string_literal: true

require_relative "core"

module AnnotateRails
  class Railtie < Rails::Railtie
    config.annotate_rails = ActiveSupport::OrderedOptions.new
    config.annotate_rails.auto_hook = true

    rake_tasks do
      next unless Rails.env.development?

      app_config = Rails.application.config.annotate_rails
      next if app_config && app_config.auto_hook == false

      AnnotateRails::Core.load_rake_tasks
    end

    console do
      AnnotateRails::Console.install!
    end
  end
end
