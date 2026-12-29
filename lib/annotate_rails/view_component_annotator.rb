# frozen_string_literal: true

require "pathname"
require_relative "source_file"
require_relative "view_component_inspector"

module AnnotateRails
  class ViewComponentAnnotator
    ANNOTATION_START = "# == Component Information"
    ANNOTATION_END = "# == End Component Information"
    MAGIC_COMMENT = /#\s*(?:-\*-\s*)?(?:coding|encoding|frozen_string_literal|warn_indent|typed):/

    Result = Struct.new(:status, :path, :message, keyword_init: true)

    def initialize(root: Dir.pwd, dry_run: false)
      @root = File.expand_path(root)
      @dry_run = dry_run
    end

    def annotate_all(components:, call_sites: nil, max_call_sites: 20)
      components.filter_map do |component|
        file = Object.const_source_location(component.name)&.first
        next unless file

        absolute = File.expand_path(file)
        next unless absolute.start_with?("#{root}/")

        metadata = ViewComponentInspector.new(component, root: root).metadata
        sites = call_sites ? (call_sites[component.name] || []) : nil
        annotate(component, absolute, metadata: metadata, call_sites: sites, max_call_sites: max_call_sites)
      end
    end

    def annotate(component, file_path, metadata:, call_sites: nil, max_call_sites: 20)
      return Result.new(status: :skipped, path: file_path, message: "file not found") unless File.file?(file_path)

      raw = File.read(file_path, encoding: "UTF-8")
      crlf = raw.include?("\r\n")
      source = crlf ? raw.gsub("\r\n", "\n") : raw
      cleaned = remove_annotation_block(source, component.name)

      lines = cleaned.lines
      class_line = class_line_index(lines, component.name)
      return Result.new(status: :skipped, path: file_path, message: "class not found") unless class_line

      insertion = insertion_index(lines, class_line)
      block = annotation_lines(metadata, call_sites, max_call_sites)
      block << "\n" unless lines[insertion]&.strip&.empty?
      lines.insert(insertion, *block)

      new_source = lines.join
      new_source += "\n" unless new_source.end_with?("\n")
      return Result.new(status: :unchanged, path: file_path) if new_source == source
      return Result.new(status: :would_change, path: file_path) if @dry_run

      write(file_path, new_source, crlf)
      Result.new(status: :annotated, path: file_path)
    rescue StandardError => e
      Result.new(status: :error, path: file_path, message: e.message)
    end

    private

    attr_reader :root

    def annotation_lines(metadata, call_sites, max_call_sites)
      lines = [ANNOTATION_START, "#"]
      add_field(lines, "Component", metadata.name)
      add_field(lines, "Parent", metadata.parent) unless blank?(metadata.parent)
      add_field(lines, "Template", metadata.template) unless blank?(metadata.template)
      add_field(lines, "Collection", ":#{metadata.collection}") unless blank?(metadata.collection)

      add_section(lines, "Slots") do
        metadata.slots.map { |slot| slot_line(slot) }
      end

      add_section(lines, "Params") do
        metadata.params.map { |param| "#   #{format_param(param)}" }
      end

      add_section(lines, "Previews") do
        metadata.previews.map { |preview| preview_line(preview) }
      end

      add_section(lines, "Call sites") do
        call_site_lines(call_sites, max_call_sites)
      end if call_sites

      lines << "#"
      lines << ANNOTATION_END
      lines.map { |line| "#{line}\n" }
    end

    def add_field(lines, label, value)
      lines << "# #{(label + ":").ljust(12)}#{value}"
    end

    def add_section(lines, title)
      entries = yield
      return if entries.empty?

      lines << "#"
      lines << "# #{title}:"
      lines.concat(entries)
    end

    def slot_line(slot)
      kind = slot.collection ? "renders_many" : "renders_one"
      entry = "#   #{kind.ljust(12)} :#{slot.name}"
      entry += " (#{slot.types.join(", ")})" if slot.types.any?
      entry
    end

    def format_param(param)
      name = param.name.to_s
      default = truncate(param.default)

      case param.kind
      when :req
        name
      when :opt
        "#{name} = #{default || "?"}"
      when :keyreq
        "#{name}:"
      when :key
        default ? "#{name}: #{default}" : "#{name}:"
      when :rest
        "*#{name}"
      when :keyrest
        "**#{name}"
      when :block
        "&#{name}"
      else
        name
      end
    end

    def preview_line(preview)
      entry = "#   #{preview.path}"
      entry += " (#{preview.examples.join(", ")})" if preview.examples.any?
      entry
    end

    def call_site_lines(call_sites, max_call_sites)
      return ["#   (none found in ERB templates)"] if call_sites.empty?

      lines = call_sites.first(max_call_sites).map { |site| "#   #{site.file}:#{site.line}" }
      remaining = call_sites.length - max_call_sites
      lines << "#   (#{remaining} more)" if remaining.positive?
      lines
    end

    def truncate(value, limit = 40)
      return nil if value.nil?

      text = value.to_s.gsub(/\s+/, " ").strip
      text.length > limit ? "#{text[0, limit - 3]}..." : text
    end

    # Removes only the block that belongs to this component. A file may contain
    # nested components, so a global sub would remove the wrong block.
    def remove_annotation_block(source, component_name)
      lines = source.lines
      class_line = class_line_index(lines, component_name)
      return source unless class_line

      region_start = class_line
      while region_start.positive?
        previous = lines[region_start - 1]
        break unless previous.strip.empty? || previous.lstrip.start_with?("#")

        region_start -= 1
      end

      start_index = (region_start...class_line).find do |index|
        lines[index].strip == ANNOTATION_START
      end
      return source unless start_index

      end_index = (start_index...class_line).find do |index|
        lines[index].strip == ANNOTATION_END
      end
      return source unless end_index

      delete_end = end_index
      delete_end += 1 if lines[delete_end + 1]&.strip&.empty?

      (lines[0...start_index] + lines[(delete_end + 1)..]).join
    end

    def class_line_index(lines, component_name)
      parsed = Prism.parse(lines.join)
      class_node = find_class(parsed.value, component_name)
      return class_node.location.start_line - 1 if class_node

      lines.index { |line| line.match?(/\A\s*class\s+/) }
    rescue StandardError
      lines.index { |line| line.match?(/\A\s*class\s+/) }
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

    def insertion_index(lines, class_line)
      index = class_line

      while index.positive?
        previous = lines[index - 1].strip
        break if previous.empty?
        break unless previous.start_with?("#")
        break if previous.match?(MAGIC_COMMENT)

        index -= 1
      end

      index
    end

    def blank?(value)
      value.nil? || value.to_s.empty?
    end

    def write(file_path, content, crlf)
      content = content.gsub("\n", "\r\n") if crlf
      content += "\n" unless content.end_with?("\n")
      SourceFile.write_atomic(file_path, content)
    end
  end
end
