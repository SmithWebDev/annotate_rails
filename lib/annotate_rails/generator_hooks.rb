# frozen_string_literal: true

require_relative "runner"

module AnnotateRails
  module GeneratorHooks
    # Prepending to Base#invoke_all avoids loading any concrete generator class
    # during application boot. Loading ActiveRecord::Generators::ModelGenerator
    # early makes Rails cache a nil :migration default, which silently skips
    # migration generation.
    module InvokeHook
      def invoke_all
        result = super
        begin
          AnnotateRails::GeneratorHooks.after_invoke(self)
        rescue StandardError => e
          warn "annotate_rails generator hook failed: #{e.full_message}"
        end
        result
      end
    end

    class << self
      def install!
        return if @installed

        require "rails/generators"
        Rails::Generators::Base.prepend(InvokeHook)
        @installed = true
      rescue LoadError => e
        warn "annotate_rails generator hooks not installed: #{e.message}"
      end

      def after_invoke(generator)
        handled = %w[
          ActiveRecord::Generators::ModelGenerator
          Rails::Generators::ControllerGenerator
          Rails::Generators::ResourceRouteGenerator
          Rails::Generators::ScaffoldControllerGenerator
        ]
        return unless handled.include?(generator.class.name)

        class_path = generator.send(:class_path)
        file_name = generator.send(:file_name)

        case generator.class.name
        when "ActiveRecord::Generators::ModelGenerator"
          path = File.join(generator.destination_root, "app", "models", *class_path, "#{file_name}.rb")
          runner(generator).organize_file(path)
        when "Rails::Generators::ControllerGenerator"
          path = File.join(generator.destination_root, "app", "controllers", *class_path, "#{file_name}_controller.rb")
          runner(generator).annotate_controller_file(path)
        when "Rails::Generators::ResourceRouteGenerator"
          path = File.join(generator.destination_root, "app", "controllers", *class_path, "#{file_name.pluralize}_controller.rb")
          runner(generator).annotate_controller_file(path)
        when "Rails::Generators::ScaffoldControllerGenerator"
          name = if generator.respond_to?(:controller_file_name, true)
            generator.send(:controller_file_name)
          else
            file_name
          end
          path = File.join(generator.destination_root, "app", "controllers", *class_path, "#{name}_controller.rb")
          runner(generator).annotate_controller_file(path)
        end
      end

      private

      def runner(generator)
        AnnotateRails::Runner.new(root: generator.destination_root, out: nil)
      end
    end
  end
end
