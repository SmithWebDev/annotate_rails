# frozen_string_literal: true

module AnnotateRails
  module ModelDiscovery
    module_function

    def models(root:)
      eager_load!
      model_root = File.expand_path(File.join(root, "app", "models"))
      base = if defined?(::ApplicationRecord)
        ::ApplicationRecord
      elsif defined?(::ActiveRecord::Base)
        ::ActiveRecord::Base
      end
      return [] unless base

      base.descendants.sort_by { |model| model.name.to_s }.filter_map do |model|
        next if model.abstract_class?
        next if model.name.nil?

        path = Object.const_source_location(model.name)&.first
        next unless path

        absolute = File.expand_path(path)
        next unless absolute.start_with?("#{model_root}/")

        [model, absolute]
      end.uniq { |_model, path| path }
    rescue StandardError
      []
    end

    def eager_load!
      return unless defined?(Rails) && Rails.respond_to?(:application) && Rails.application

      Rails.application.eager_load!
    rescue StandardError
      nil
    end
  end
end
