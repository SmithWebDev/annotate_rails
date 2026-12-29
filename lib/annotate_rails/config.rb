# frozen_string_literal: true

require "yaml"
require_relative "sections"

module AnnotateRails
  class ConfigError < StandardError; end

  class Config
    MODULE_NAMES = %w[models routes controllers callbacks view_components organize].freeze
    DEFAULT_ON_MODULES = %w[models routes controllers callbacks organize].freeze
    CONTROLLER_MODES = %w[inline summary both].freeze
    VIEW_COMPONENT_PROVIDERS = %w[view_component].freeze

    DEFAULTS = {
      "modules" => {
        "models" => true,
        "routes" => true,
        "controllers" => true,
        "callbacks" => true,
        "view_components" => false,
        "organize" => true
      },
      "controller_annotations" => "inline",
      "view_components" => {
        "provider" => "view_component",
        "call_sites" => true,
        "max_call_sites" => 20,
        "skip" => []
      },
      "organize" => {
        "reorder_existing" => true,
        "preserve_order_sensitive" => true,
        "backup" => true,
        "backup_dir" => ".annotate_rails/backups",
        "backup_limit" => 10,
        "section_order" => Sections::ORDER.map(&:to_s)
      }
    }.freeze

    class << self
      def load(path = nil)
        new(path)
      end
    end

    attr_reader :path, :data

    def initialize(path = nil)
      @path = path || File.join(Dir.pwd, ".annotate_rails.yml")
      @data = deep_merge(DEFAULTS, read_file)
      validate!
    end

    def enabled?(module_name)
      !!data.dig("modules", module_name.to_s)
    end

    def modules
      data.fetch("modules")
    end

    def controller_annotations
      data.fetch("controller_annotations")
    end

    def view_components
      data.fetch("view_components")
    end

    def view_component_call_sites?
      !!view_components["call_sites"]
    end

    def max_view_component_call_sites
      Integer(view_components["max_call_sites"])
    end

    def view_component_skip
      Array(view_components["skip"]).map(&:to_s)
    end

    def organize
      data.fetch("organize")
    end

    def reorder_existing?
      !!organize["reorder_existing"]
    end

    def preserve_order_sensitive?
      !!organize["preserve_order_sensitive"]
    end

    def backup?
      !!organize["backup"]
    end

    def backup_dir
      organize["backup_dir"]
    end

    def backup_limit
      Integer(organize["backup_limit"])
    end

    def section_order
      organize.fetch("section_order").map(&:to_sym)
    end

    private

    def read_file
      return {} unless File.file?(path)

      YAML.safe_load(File.read(path), permitted_classes: [], aliases: false) || {}
    rescue Psych::SyntaxError => e
      raise ConfigError, "Invalid YAML in #{path}: #{e.message}"
    end

    def validate!
      unknown_modules = modules.keys - MODULE_NAMES
      unless unknown_modules.empty?
        raise ConfigError, "Unknown modules in #{path}: #{unknown_modules.join(", ")}"
      end

      unless CONTROLLER_MODES.include?(controller_annotations)
        raise ConfigError,
          "controller_annotations must be one of #{CONTROLLER_MODES.join(", ")} in #{path}"
      end

      unknown_sections = section_order - Sections::ORDER
      unless unknown_sections.empty?
        raise ConfigError, "Unknown sections in #{path}: #{unknown_sections.join(", ")}"
      end

      unless backup_limit.positive?
        raise ConfigError, "organize.backup_limit must be positive in #{path}"
      end

      unless VIEW_COMPONENT_PROVIDERS.include?(view_components["provider"])
        raise ConfigError,
          "view_components.provider must be one of #{VIEW_COMPONENT_PROVIDERS.join(", ")} in #{path}"
      end

      unless [true, false].include?(view_components["call_sites"])
        raise ConfigError, "view_components.call_sites must be true or false in #{path}"
      end

      unless max_view_component_call_sites.positive?
        raise ConfigError, "view_components.max_call_sites must be positive in #{path}"
      end
    end

    def deep_merge(base, override)
      base.merge(override) do |_key, base_value, override_value|
        if base_value.is_a?(Hash) && override_value.is_a?(Hash)
          deep_merge(base_value, override_value)
        else
          override_value
        end
      end
    end
  end
end
