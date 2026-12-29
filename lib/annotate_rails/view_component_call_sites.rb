# frozen_string_literal: true

require "pathname"
require "set"

module AnnotateRails
  class ViewComponentCallSites
    Site = Struct.new(:file, :line, keyword_init: true)
    Result = Struct.new(:sites, :available, :message, keyword_init: true)

    TEMPLATE_PATTERNS = %w[
      html.erb erb html.herb herb turbo_stream.erb turbo_stream.herb
    ].freeze

    def initialize(root:, known_components:, herb: :auto)
      @root = File.expand_path(root)
      @known_components = Set.new(Array(known_components).map(&:to_s))
      @herb = herb == :auto ? detect_herb : herb
    end

    def available?
      @herb.respond_to?(:parse)
    end

    def scan
      unless available?
        return Result.new(
          sites: {},
          available: false,
          message: "Herb is not installed; view component call sites were not indexed. " \
            "Add `gem \"herb\"` (Ruby >= 3.3) or set view_components.call_sites: false."
        )
      end

      sites = Hash.new { |hash, key| hash[key] = [] }
      visitor_class = build_visitor(sites)

      template_files.each do |file|
        source = File.read(file)
        parsed = @herb.parse(source, render_nodes: true, prism_nodes: true)
        parsed.value.accept(visitor_class.new { |node| collect(node, file, sites) })
      rescue StandardError
        next
      end

      sites.each_value do |entries|
        entries.sort_by! { |site| [site.file, site.line] }
        entries.uniq! { |site| [site.file, site.line] }
      end

      Result.new(sites: sites, available: true, message: nil)
    end

    private

    def detect_herb
      return ::Herb if defined?(::Herb)

      require "herb"
      ::Herb
    rescue LoadError
      nil
    end

    def build_visitor(sites)
      Class.new(@herb::Visitor) do
        define_method(:initialize) do |&block|
          @block = block
          super()
        end

        define_method(:visit_erb_render_node) do |node|
          @block.call(node)
          super(node)
        end
      end
    end

    def template_files
      Dir.glob(
        File.join(
          @root,
          "app",
          "{views,components}",
          "**",
          "*.{#{TEMPLATE_PATTERNS.join(",")}}"
        )
      ).sort
    end

    def collect(node, file, sites)
      expression = node.keywords&.object&.value || node.keywords&.renderable&.value
      return if expression.nil? || expression.empty?

      constant = first_constant(expression)
      return unless constant && @known_components.include?(constant)

      sites[constant] << Site.new(file: relative(file), line: node.location.start.line)
    end

    def first_constant(expression)
      result = Prism.parse(expression)
      return nil unless result.success?

      constant_name(result.value.statements.body.first)
    rescue StandardError
      nil
    end

    def constant_name(node)
      case node
      when Prism::CallNode
        constant_name(node.receiver)
      when Prism::ConstantReadNode
        node.name.to_s
      when Prism::ConstantPathNode
        prefix = constant_name(node.parent)
        prefix ? "#{prefix}::#{node.name}" : node.name.to_s
      when Prism::ParenthesesNode
        statements = node.body
        constant_name(statements.is_a?(Prism::StatementsNode) ? statements.body.first : node.body)
      when Prism::StatementsNode
        constant_name(node.body.first)
      end
    end

    def relative(path)
      Pathname.new(File.expand_path(path)).relative_path_from(Pathname.new(@root)).to_s
    rescue StandardError
      path.to_s
    end
  end
end
