# frozen_string_literal: true

require_relative "runner"

module AnnotateRails
  module GeneratorHooks
    module ModelHook
      def create_model_file
        super
        path = File.join(destination_root, "app", "models", *class_path, "#{file_name}.rb")
        AnnotateRails::Runner.new(root: destination_root, out: nil).organize_file(path)
      rescue StandardError => e
        say_status :annotate_rails, e.message, :red
      end
    end

    module ControllerHook
      def add_routes
        super
        path = File.join(destination_root, "app", "controllers", *class_path, "#{file_name}_controller.rb")
        AnnotateRails::Runner.new(root: destination_root, out: nil).annotate_controller_file(path)
      rescue StandardError => e
        say_status :annotate_rails, e.message, :red
      end
    end

    module ResourceRouteHook
      def add_resource_route
        super
        path = File.join(destination_root, "app", "controllers", *class_path, "#{file_name.pluralize}_controller.rb")
        AnnotateRails::Runner.new(root: destination_root, out: nil).annotate_controller_file(path)
      rescue StandardError => e
        say_status :annotate_rails, e.message, :red
      end
    end

    class << self
      def install!
        return if @installed

        require "rails/generators"
        require "rails/generators/rails/model/model_generator"
        require "rails/generators/active_record/model/model_generator"
        require "rails/generators/rails/controller/controller_generator"
        require "rails/generators/rails/resource_route/resource_route_generator"

        ActiveRecord::Generators::ModelGenerator.prepend(ModelHook)
        Rails::Generators::ControllerGenerator.prepend(ControllerHook)
        Rails::Generators::ResourceRouteGenerator.prepend(ResourceRouteHook)
        @installed = true
      rescue LoadError => e
        warn "annotate_rails generator hooks not installed: #{e.message}"
      end
    end
  end
end
