# frozen_string_literal: true

require "pathname"
require_relative "config"
require_relative "model_discovery"
require_relative "model_metadata"
require_relative "model_organizer"
require_relative "sections"

module AnnotateRails
  # Writable view over the organize section. Shared by the config object and
  # the AnnotateRails.organize shortcut.
  class OrganizeProxy
    def initialize(config)
      @config = config
    end

    def section_order
      @config.section_order
    end

    def section_order=(value)
      @config.section_order = value
    end

    def effective_section_order
      @config.effective_section_order
    end

    def save
      @config.save
    end

    def update(section_order: nil)
      self.section_order = section_order if section_order
      self
    end
  end

  class << self
    # Loads and memoizes the project config. The console uses the current
    # directory; tests and explicit callers can pass a root.
    def config(root: nil)
      root ||= Dir.pwd
      if @config.nil? || @config_root != root
        @config = Config.load(File.join(root, ".annotate_rails.yml"))
        @config_root = root
      end
      @config
    end

    def reset_config!
      @config = nil
      @config_root = nil
    end

    def organize(root: nil)
      OrganizeProxy.new(config(root: root))
    end

    def sections
      Sections::ORDER
    end

    def section_order(root: nil)
      config(root: root).section_order
    end

    def section_order=(value)
      config.section_order = value
    end

    # Prints the organized source for a model without writing anything.
    # Returns the ModelOrganizer::Result.
    def preview(model, section_order: nil, reorder_existing: nil, insert_only: nil, root: nil, out: $stdout)
      root ||= Dir.pwd
      model = resolve_model(model)
      file = Object.const_source_location(model.name)&.first

      unless file && File.file?(file)
        out.puts "No source file found for #{model.name}"
        return nil
      end

      order = section_order ? normalize_order(section_order) : config(root: root).section_order
      reorder = if insert_only
        false
      elsif !reorder_existing.nil?
        !!reorder_existing
      else
        config(root: root).reorder_existing?
      end

      organizer = ModelOrganizer.new(
        metadata: ModelMetadata.for(model),
        section_order: order,
        reorder_existing: reorder,
        preserve_order_sensitive: config(root: root).preserve_order_sensitive?,
        model_name: model.name
      )
      result = organizer.organize(File.read(file))

      out.puts "# annotate_rails preview for #{model.name}"
      out.puts "# Source: #{relative(file, root)}"
      out.puts "# Status: #{result.status}"
      result.warnings.each { |warning| out.puts "# Warning: #{warning}" }
      out.puts "# Not written. Apply with: rails annotate_rails:organize"

      if section_order
        out.puts "#"
        out.puts "# To keep this order, add to .annotate_rails.yml:"
        out.puts "organize:"
        out.puts "  section_order:"
        order.each { |key| out.puts "    - #{key}" }

        missing = Sections::ORDER - order
        unless missing.empty?
          out.puts "# Missing sections are appended in canonical order: #{missing.join(", ")}"
        end
      end

      out.puts
      out.puts result.source
      result
    end

    def preview_all(section_order: nil, root: nil, out: $stdout)
      root ||= Dir.pwd
      order = section_order ? normalize_order(section_order) : config(root: root).section_order

      ModelDiscovery.models(root: root).each do |model, file|
        organizer = ModelOrganizer.new(
          metadata: ModelMetadata.for(model),
          section_order: order,
          reorder_existing: config(root: root).reorder_existing?,
          preserve_order_sensitive: config(root: root).preserve_order_sensitive?,
          model_name: model.name
        )
        result = organizer.organize(File.read(file))

        out.puts "#{result.status}: #{relative(file, root)}"
        result.warnings.each { |warning| out.puts "  warning: #{warning}" }
      end
    end

    private

    def resolve_model(model)
      model.is_a?(String) ? model.constantize : model
    end

    def normalize_order(order)
      keys = Array(order).map(&:to_sym)
      unknown = keys - Sections::ORDER
      raise ConfigError, "Unknown sections: #{unknown.join(", ")}" unless unknown.empty?

      duplicates = keys.tally.select { |_key, count| count > 1 }.keys
      raise ConfigError, "Duplicate sections: #{duplicates.join(", ")}" unless duplicates.empty?

      keys
    end

    def relative(path, root)
      Pathname.new(File.expand_path(path))
        .relative_path_from(Pathname.new(File.expand_path(root)))
        .to_s
    rescue StandardError
      path.to_s
    end
  end
end
