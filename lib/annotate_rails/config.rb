# frozen_string_literal: true

require "fileutils"
require "yaml"
require_relative "backup"
require_relative "sections"
require_relative "source_file"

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
      "console" => {
        "hirb" => false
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

    def console_hirb?
      !!data.fetch("console")["hirb"]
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

    def section_order=(value)
      keys = Array(value).map(&:to_sym)
      unknown = keys - Sections::ORDER
      unless unknown.empty?
        raise ConfigError, "Unknown sections: #{unknown.join(", ")}"
      end

      duplicates = keys.tally.select { |_key, count| count > 1 }.keys
      unless duplicates.empty?
        raise ConfigError, "Duplicate sections: #{duplicates.join(", ")}"
      end

      data["organize"]["section_order"] = keys.map(&:to_s)
    end

    def effective_section_order
      section_order + (Sections::ORDER - section_order)
    end

    # Writes the current section_order back to the config file, preserving
    # everything outside the section_order block. The previous config is
    # backed up first.
    def save(path = @path)
      validate_section_order!
      existing = File.file?(path)
      content = existing ? update_existing_config(File.read(path)) : new_config_content
      backup_config(path) if existing
      SourceFile.write_atomic(path, content)
      path
    end

    private

    def validate_section_order!
      keys = section_order
      unknown = keys - Sections::ORDER
      unless unknown.empty?
        raise ConfigError, "Unknown sections: #{unknown.join(", ")}"
      end

      duplicates = keys.tally.select { |_key, count| count > 1 }.keys
      unless duplicates.empty?
        raise ConfigError, "Duplicate sections: #{duplicates.join(", ")}"
      end

      missing = Sections::ORDER - keys
      unless missing.empty?
        raise ConfigError, "section_order is missing: #{missing.join(", ")}"
      end
    end

    def new_config_content
      [
        "# annotate_rails configuration\n",
        "organize:\n",
        *section_order_block("  ")
      ].join
    end

    def section_order_block(indent)
      [
        "#{indent}section_order:\n",
        *section_order.map { |key| "#{indent}  - #{key}\n" }
      ]
    end

    def update_existing_config(source)
      lines = source.lines
      organize_index = lines.index { |line| line.match?(/\Aorganize:\s*(?:#.*)?\n?\z/) }

      unless organize_index
        lines << "\n" unless lines.empty? || lines.last.strip.empty?
        lines << "organize:\n"
        lines.concat(section_order_block("  "))
        return lines.join
      end

      child_indent = detect_child_indent(lines, organize_index)
      block = section_order_block(child_indent)
      section_index = find_section_order_index(lines, organize_index, child_indent)

      if section_index
        end_index = section_index + 1
        while end_index < lines.length
          line = lines[end_index]
          break if line.match?(/\A\S/)
          break if line.match?(/\A#{Regexp.escape(child_indent)}\S/)

          end_index += 1
        end
        lines[section_index...end_index] = block
      else
        insert_at = organize_index + 1
        insert_at += 1 while insert_at < lines.length && !lines[insert_at].match?(/\A\S/)
        lines.insert(insert_at, *block)
      end

      lines.join
    end

    def detect_child_indent(lines, organize_index)
      index = organize_index + 1
      while index < lines.length
        line = lines[index]
        break if line.match?(/\A\S/)

        indent = line[/\A( *)/, 1]
        return indent unless line.strip.empty? || line.lstrip.start_with?("#")
        return indent unless indent.empty?

        index += 1
      end

      "  "
    end

    def find_section_order_index(lines, organize_index, child_indent)
      index = organize_index + 1
      pattern = /\A#{Regexp.escape(child_indent)}section_order:\s*(?:#.*)?\n?\z/

      while index < lines.length
        line = lines[index]
        break if line.match?(/\A\S/)
        return index if line.match?(pattern)

        index += 1
      end

      nil
    end

    def backup_config(path)
      Backup.new(
        root: File.dirname(path),
        dir: ".annotate_rails/backups/config",
        limit: 10
      ).save(path, File.read(path), name: "annotate_rails.yml")
    end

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

      unless [true, false].include?(data.fetch("console")["hirb"])
        raise ConfigError, "console.hirb must be true or false in #{path}"
      end
    end

    def deep_merge(base, override)
      result = deep_dup(base)

      override.each do |key, value|
        result[key] = if result[key].is_a?(Hash) && value.is_a?(Hash)
          deep_merge(result[key], value)
        else
          deep_dup(value)
        end
      end

      result
    end

    def deep_dup(value)
      case value
      when Hash
        value.each_with_object({}) do |(key, nested), result|
          result[key] = deep_dup(nested)
        end
      when Array
        value.map { |nested| deep_dup(nested) }
      else
        value
      end
    end
  end
end
