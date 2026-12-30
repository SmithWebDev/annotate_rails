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

  module Console
    module_function

    def install!(hirb: :auto, out: $stderr, root: nil)
      install_model_aliases

      begin
        config = AnnotateRails.config(root: root)
      rescue ConfigError => e
        out.puts "annotate_rails config error: #{e.message}"
        return
      end

      return unless config.console_hirb?
      return if hirb == false

      begin
        require "irb"

        if hirb == :auto
          require "hirb"
          hirb = Hirb
        end

        if hirb.nil?
          out.puts "Hirb is not installed; add `gem \"hirb\"` or set console.hirb: false."
          return
        end

        hirb.enable
      rescue LoadError
        out.puts "Hirb is not installed; add `gem \"hirb\"` or set console.hirb: false."
      rescue StandardError => e
        out.puts "Hirb could not be enabled: #{e.message}"
      end
    end

    # Adds User.probe and User.print_fixture in the console. Existing methods,
    # such as model_probe's, win; only missing methods are defined.
    def install_model_aliases
      return unless defined?(::ActiveRecord::Base)

      base = ::ActiveRecord::Base

      unless base.respond_to?(:probe)
        base.define_singleton_method(:probe) do |**options|
          AnnotateRails.probe(self, **options)
        end
      end

      unless base.respond_to?(:print_fixture)
        base.define_singleton_method(:print_fixture) do |**options|
          AnnotateRails.print_fixture(self, **options)
        end
      end

      unless base.respond_to?(:preview)
        base.define_singleton_method(:preview) do |**options|
          AnnotateRails.preview(self, **options)
        end
      end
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

    # Generates the model_probe-style fixture stub without writing anything.
    def generate_fixture(model)
      model = resolve_model(model)
      metadata = ModelMetadata.for(model)

      lines = ["#{model.name.underscore}_fixture:"]
      metadata.fixture_columns.each do |column|
        value = column.default.nil? ? column.type : column.default
        lines << "  #{column.name}: #{value}"
      end
      lines.join("\n")
    end

    def print_fixture(model, out: $stdout)
      out.puts generate_fixture(model)
      nil
    rescue StandardError => e
      out.puts "print_fixture failed: #{e.message}"
      nil
    end

    # Prints a model_probe-style summary without writing anything.
    def probe(model, out: $stdout)
      model = resolve_model(model)
      lines = probe_lines(model)
      out.puts lines
      lines
    rescue StandardError => e
      out.puts "probe failed: #{e.message}"
      nil
    end

    private

    def probe_lines(model)
      metadata = ModelMetadata.for(model)
      lines = ["# annotate_rails probe for #{model.name}"]
      lines << "# Table: #{model.table_name}" if model.respond_to?(:table_name)
      lines << "# Primary key: #{model.primary_key}" if model.respond_to?(:primary_key)
      lines << "#"
      lines.concat(column_lines(metadata))
      lines << "#"
      lines.concat(association_lines(model, metadata))
      lines << "#"
      lines.concat(validation_lines(model, metadata))
      lines << "#"
      lines.concat(index_lines(model))
      lines.join("\n")
    end

    def column_lines(metadata)
      columns = metadata.columns.sort_by do |column|
        [column.name == metadata.primary_key ? 0 : 1, column.name]
      end
      return ["# Columns: (unavailable)"] if columns.empty?

      name_width = columns.map { |column| column.name.length }.max
      type_width = columns.map { |column| column.type.to_s.length }.max
      lines = ["# Columns:"]

      columns.each do |column|
        flags = []
        flags << "not null" unless column.null
        flags << "primary key" if column.name == metadata.primary_key
        flags << "default=#{column.default.inspect}" unless column.default.nil?
        flags << "limit=#{column.limit}" if column.limit
        lines << "#   #{column.name.ljust(name_width)}  #{column.type.to_s.ljust(type_width)}  #{flags.join(", ")}".rstrip
      end

      lines
    end

    def association_lines(model, metadata)
      associations = if model.respond_to?(:reflect_on_all_associations)
        model.reflect_on_all_associations.map do |association|
          "#{association.macro} :#{association.name}"
        end
      else
        []
      end
      associations = metadata.associations if associations.empty?

      return ["# Associations: (none)"] if associations.empty?

      ["# Associations:", *associations.uniq.map { |line| "#   #{line}" }]
    end

    def validation_lines(model, metadata)
      validations = if model.respond_to?(:validators)
        model.validators.map { |validator| format_validator(validator) }
      else
        []
      end
      validations = metadata.validations if validations.empty?

      return ["# Validations: (none)"] if validations.empty?

      ["# Validations:", *validations.uniq.map { |line| "#   #{line}" }]
    end

    def format_validator(validator)
      attributes = validator.attributes.map { |attribute| ":#{attribute}" }.join(", ")
      options = validator.options.empty? ? "true" : validator.options.inspect
      "validates #{attributes}, #{validator.kind}: #{options}"
    rescue StandardError
      "validates #{validator.attributes.map { |attribute| ":#{attribute}" }.join(", ")}"
    end

    def index_lines(model)
      return ["# Indexes: (unavailable)"] unless model.respond_to?(:connection) && model.respond_to?(:table_name)

      indexes = model.connection.indexes(model.table_name)
      return ["# Indexes: (none)"] if indexes.empty?

      lines = ["# Indexes:"]
      indexes.sort_by(&:name).each do |index|
        entry = "#   #{index.name} (#{index.columns.join(", ")})"
        entry += " unique" if index.unique
        entry += " where(#{index.where})" if index.where
        lines << entry
      end
      lines
    rescue StandardError
      ["# Indexes: (unavailable)"]
    end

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
