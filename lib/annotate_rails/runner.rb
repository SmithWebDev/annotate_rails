# frozen_string_literal: true

require "pathname"
require_relative "config"
require_relative "backup"
require_relative "model_discovery"
require_relative "modules"

module AnnotateRails
  class Runner
    MODULE_ORDER = %i[models routes controllers callbacks view_components organize].freeze
    MODULE_CLASSES = {
      models: Modules::Models,
      routes: Modules::Routes,
      controllers: Modules::Controllers,
      callbacks: Modules::Callbacks,
      view_components: Modules::ViewComponents,
      organize: Modules::Organize
    }.freeze

    attr_reader :config, :root, :out

    def initialize(config: nil, root: Dir.pwd, dry_run: false, out: $stdout, verbose: false)
      @config = config || Config.load(File.join(root, ".annotate_rails.yml"))
      @root = File.expand_path(root)
      @dry_run = dry_run
      @out = out
      @verbose = verbose
    end

    def dry_run?
      @dry_run
    end

    def verbose?
      @verbose
    end

    def run_all
      MODULE_ORDER.filter_map do |name|
        next unless config.enabled?(name)

        run(name)
      end
    end

    def run(name)
      klass = MODULE_CLASSES[name.to_sym]
      raise ArgumentError, "unknown module: #{name}" unless klass

      result = klass.new(self).run
      print_result(result)
      result
    end

    def run_after_migration
      run_all
    end

    def models
      @models ||= ModelDiscovery.models(root: root)
    end

    def backup
      @backup ||= Backup.new(root: root, dir: config.backup_dir, limit: config.backup_limit)
    end

    def reload_routes!
      return unless defined?(Rails) && Rails.respond_to?(:application) && Rails.application

      Rails.application.reload_routes!
    rescue StandardError
      nil
    end

    def organize_file(path, metadata: nil)
      metadata ||= ModelMetadata.from_columns([])
      source = File.read(path)
      organizer = ModelOrganizer.new(
        metadata: metadata,
        section_order: config.section_order,
        reorder_existing: config.reorder_existing?,
        preserve_order_sensitive: config.preserve_order_sensitive?,
        model_name: file_model_name(path)
      )
      organized = organizer.organize(source)

      if organized.status == :organized && !dry_run?
        backup.save(path, source) if config.backup?
        SourceFile.write_atomic(path, organized.source)
      end

      organized
    end

    def annotate_controller_file(path)
      reload_routes!
      ControllerAnnotator.new(
        routes: RouteMapper.new.routes,
        mode: config.controller_annotations,
        root: root,
        dry_run: dry_run?
      ).annotate_file(path)
    end

    private

    def file_model_name(path)
      models_root = File.join(root, "app", "models")
      relative = Pathname.new(File.expand_path(path))
        .relative_path_from(Pathname.new(models_root))
        .to_s
        .sub(/\.rb\z/, "")

      parts = relative.split("/")
      parts[-1] = parts[-1].split("_").map(&:capitalize).join
      parts.join("::")
    rescue StandardError
      nil
    end

    def print_result(result)
      return unless out

      out.puts "[annotate_rails:#{result.name}] #{result.status}"
      result.messages.each { |message| out.puts "  #{message}" }
    end
  end
end
