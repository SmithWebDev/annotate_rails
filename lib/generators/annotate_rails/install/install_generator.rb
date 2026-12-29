# frozen_string_literal: true

require "rails/generators"
require "annotate_rails"

module AnnotateRails
  module Generators
    class InstallGenerator < Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)

      class_option :only, type: :string, default: nil, desc: "Comma-separated modules to enable"
      class_option :skip_models, type: :boolean, default: false
      class_option :skip_routes, type: :boolean, default: false
      class_option :skip_controllers, type: :boolean, default: false
      class_option :skip_callbacks, type: :boolean, default: false
      class_option :skip_organize, type: :boolean, default: false
      class_option :view_components, type: :boolean, default: false, desc: "Enable the default-off view_components module"
      class_option :hirb, type: :boolean, default: false, desc: "Enable Hirb in the Rails console (requires gem 'hirb')"
      class_option :controller_annotations, type: :string, default: "inline", desc: "inline, summary, or both"
      class_option :preview, type: :boolean, default: false, desc: "Preview organization on existing models without writing"
      class_option :skip_initial_run, type: :boolean, default: false

      def create_config
        create_file ".annotate_rails.yml", config_contents
      end

      def create_hook
        source_paths << File.expand_path("../hook/templates", __dir__)
        copy_file "annotate_rails.rake", "lib/tasks/annotate_rails.rake"
      end

      def create_generator_hook
        create_file "config/initializers/annotate_rails.rb", <<~RUBY
          # frozen_string_literal: true

          require "annotate_rails"

          AnnotateRails::GeneratorHooks.install!
        RUBY
      end

      def ensure_annotaterb_config
        return if File.exist?(File.join(destination_root, ".annotaterb.yml"))

        generate "annotate_rb:config"
      rescue StandardError => e
        say_status :warning, "could not generate .annotaterb.yml: #{e.message}", :yellow
      end

      def warn_about_annotaterb_hook
        return unless File.exist?(File.join(destination_root, "lib/tasks/annotate_rb.rake"))

        say_status :warning,
          "lib/tasks/annotate_rb.rake exists. AnnotateRails runs annotaterb itself; remove it to avoid double annotation.",
          :yellow
      end

      def add_gitignore_entry
        path = File.join(destination_root, ".gitignore")

        unless File.exist?(path)
          create_file ".gitignore", "# See https://git-scm.com/docs/gitignore\n\n.annotate_rails/\n"
          return
        end

        return if File.read(path).include?(".annotate_rails/")

        append_to_file ".gitignore", "\n.annotate_rails/\n"
      end

      def run_initial_pass
        return if options[:skip_initial_run]

        if options[:preview]
          AnnotateRails::Runner.new(root: destination_root, dry_run: true).run_all
          say_status :annotate_rails,
            "Preview only; no model files were written. Run `rails annotate_rails:organize` to apply.",
            :yellow
          return
        end

        AnnotateRails::Runner.new(root: destination_root).run_all
      rescue StandardError => e
        say_status :warning, "initial annotate_rails run failed: #{e.message}", :yellow
      end

      def print_preview_hint
        say "Preview a model: rails annotate_rails:preview[User]"
        say "In rails console: AnnotateRails.preview(User)"
        say "Custom order:     AnnotateRails.preview(User, section_order: [...])"
      end

      def print_console_hint
        return unless options[:hirb]

        say "Hirb is enabled in config; ensure `gem \"hirb\"` is in the Gemfile."
      end

      private

      def enabled_modules
        @enabled_modules ||= if options[:only]
          options[:only].split(",").map(&:strip).reject(&:empty?)
        else
          modules = AnnotateRails::Config::DEFAULT_ON_MODULES.reject { |name| options[:"skip_#{name}"] }
          modules << "view_components" if options[:view_components]
          modules
        end
      end

      def config_contents
        modules = AnnotateRails::Config::MODULE_NAMES.map do |name|
          comment = if name == "view_components"
            "   # default off; enable with --view-components or set true"
          else
            ""
          end
          "  #{name}: #{enabled_modules.include?(name)}#{comment}"
        end.join("\n")

        <<~YAML
          # annotate_rails configuration
          modules:
          #{modules}

          controller_annotations: #{options[:controller_annotations]}

          view_components:
            # call_sites requires the optional herb gem; without it the section is skipped
            call_sites: true
            max_call_sites: 20
            skip: []

          console:
            # requires the optional hirb gem
            hirb: #{options[:hirb]}

          organize:
            # true = full reorganization; false = insert-only (no code motion)
            reorder_existing: true
            preserve_order_sensitive: true
            backup: true
            backup_dir: .annotate_rails/backups
            backup_limit: 10
            section_order:
              - extends
              - includes
              - constants
              - attrs
              - enums
              - associations
              - validations
              - callbacks
              - scopes
              - additional_config
              - class_methods
              - public_instance_methods
              - protected_instance_methods
              - private_instance_methods
        YAML
      end
    end
  end
end
