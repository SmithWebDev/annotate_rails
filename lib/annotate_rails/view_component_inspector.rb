# frozen_string_literal: true

require "pathname"
require_relative "model_discovery"

module AnnotateRails
  class ViewComponentInspector
    Metadata = Struct.new(:name, :parent, :template, :collection, :slots, :params, :previews, keyword_init: true)
    Slot = Struct.new(:name, :collection, :types, keyword_init: true)
    Param = Struct.new(:name, :kind, :default, keyword_init: true)
    PreviewInfo = Struct.new(:path, :examples, keyword_init: true)

    TEMPLATE_EXTENSIONS = %w[html.erb html.herb html.slim html.haml].freeze
    DEFAULT_INITIALIZE_OWNERS = [BasicObject, Object, Kernel].freeze

    class << self
      def components(root: Dir.pwd, skip: [])
        return [] unless defined?(::ViewComponent::Base)

        AnnotateRails::ModelDiscovery.eager_load!
        skip = Array(skip).map(&:to_s)

        ::ViewComponent::Base.descendants
          .sort_by { |component| component.name.to_s }
          .select { |component| component?(component) }
          .reject { |component| skip.include?(component.name) }
      rescue StandardError
        []
      end

      def component?(component)
        return false if component == ::ViewComponent::Base
        return false if component.name.nil?
        return true if sidecar_files(component).any?

        call_method = component.instance_method(:call)
        call_method.owner != ::ViewComponent::Base
      rescue StandardError
        false
      end

      def sidecar_files(component)
        component.sidecar_files(TEMPLATE_EXTENSIONS)
      rescue StandardError
        []
      end
    end

    def initialize(component, root: Dir.pwd)
      @component = component
      @root = File.expand_path(root)
    end

    def metadata
      Metadata.new(
        name: component.name,
        parent: component.superclass&.name,
        template: template,
        collection: collection,
        slots: slots,
        params: params,
        previews: previews
      )
    end

    private

    attr_reader :component, :root

    def template
      files = self.class.sidecar_files(component).sort
      if files.any?
        first = relative(files.first)
        return files.length == 1 ? first : "#{first} (+#{files.length - 1})"
      end

      location = component.instance_method(:call).source_location
      return nil unless location

      "inline (#{relative(location[0])}:#{location[1]})"
    rescue StandardError
      nil
    end

    def collection
      provided = component.instance_variable_get(:@__vc_provided_collection_parameter)
      provided || component.send(:__vc_collection_parameter)
    rescue StandardError
      nil
    end

    def slots
      return [] unless component.respond_to?(:registered_slots)

      component.registered_slots.map do |name, config|
        Slot.new(
          name: name.to_s,
          collection: !!config[:collection],
          types: slot_types(config)
        )
      end.sort_by(&:name)
    rescue StandardError
      []
    end

    def slot_types(config)
      if config[:renderable_hash]
        config[:renderable_hash].keys.map(&:to_s)
      elsif config[:renderable]
        [config[:renderable].name.to_s]
      elsif config[:renderable_class_name]
        [config[:renderable_class_name].to_s]
      else
        []
      end
    end

    def params
      method = component.instance_method(:initialize)
      return [] if DEFAULT_INITIALIZE_OWNERS.include?(method.owner)

      defaults = default_values
      method.parameters.map do |kind, name|
        Param.new(
          name: name&.to_s,
          kind: kind,
          default: name ? defaults[name.to_s] : nil
        )
      end
    rescue StandardError
      []
    end

    def default_values
      @default_values ||= begin
        file = Object.const_source_location(component.name)&.first
        if file && File.file?(file)
          class_node = find_class(Prism.parse(File.read(file)).value, component.name)
          def_node = find_initialize(class_node)
          def_node ? extract_defaults(def_node) : {}
        else
          {}
        end
      end
    rescue StandardError
      {}
    end

    def find_initialize(class_node)
      body = class_node&.body
      return nil unless body.is_a?(Prism::StatementsNode)

      body.body.find do |statement|
        statement.is_a?(Prism::DefNode) && statement.name == :initialize && statement.receiver.nil?
      end
    end

    def extract_defaults(def_node)
      parameters = def_node.parameters
      return {} unless parameters

      defaults = {}
      (parameters.optionals + parameters.keywords).each do |param|
        value = param.respond_to?(:value) ? param.value : nil
        next unless param.respond_to?(:name) && param.name && value

        defaults[param.name.to_s] = value.slice.gsub(/\s+/, " ").strip
      end
      defaults
    end

    def find_class(node, target, namespace = [])
      case node
      when Prism::ProgramNode
        find_class(node.statements, target, namespace)
      when Prism::StatementsNode
        node.body.each do |child|
          found = find_class(child, target, namespace)
          return found if found
        end
        nil
      when Prism::ModuleNode
        find_class(node.body, target, namespace + [node.name.to_s])
      when Prism::ClassNode
        full_name = (namespace + [node.name.to_s]).join("::")
        return node if full_name == target || node.name.to_s == target.split("::").last

        find_class(node.body, target, namespace + [node.name.to_s])
      end
    end

    def previews
      return [] unless defined?(::ViewComponent::Preview)

      component_names = [component.name.underscore, component.name.demodulize.underscore]
      ::ViewComponent::Preview.all
        .select { |preview| component_names.include?(preview.preview_name) }
        .map do |preview|
          location = Object.const_source_location(preview.name)&.first
          PreviewInfo.new(
            path: location ? relative(location) : preview.name,
            examples: preview.examples
          )
        end
        .sort_by(&:path)
    rescue StandardError
      []
    end

    def relative(path)
      Pathname.new(File.expand_path(path)).relative_path_from(Pathname.new(root)).to_s
    rescue StandardError
      path.to_s
    end
  end
end
