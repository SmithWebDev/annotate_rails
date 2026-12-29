# frozen_string_literal: true

require "pathname"
require_relative "source_file"

module AnnotateRails
  class ControllerAnnotator
    Result = Struct.new(:status, :path, :message, keyword_init: true)

    SUMMARY_MARKER = /\A\s*# == Controller Information\s*\z/
    INLINE_PATTERN = /\A[ \t]*#[ \t]+(?:GET|POST|PATCH|PUT|DELETE|HEAD|OPTIONS|ANY)[ \t]+\S+(?:[ \t]+\([a-z0-9_]+_path\))?[ \t]*\z/
    SCAFFOLD_ROUTE_PATTERN = /\A[ \t]*#[ \t]+(?:GET|POST|PATCH\/PUT|PUT|DELETE)[ \t]+\S+(?:[ \t]+or[ \t]+\S+)?[ \t]*\z/
    FILTER_PATTERN = /\A(?:(?:prepend_|append_)?(?:before|after|around)_(?:action|filter)|skip_(?:before|after|around)_action)\z/
    MAGIC_COMMENT = /#\s*(?:-\*-\s*)?(?:coding|encoding|frozen_string_literal|warn_indent|typed):/

    attr_reader :routes, :mode, :root

    def initialize(routes:, mode: "inline", root: Dir.pwd, dry_run: false)
      @routes = routes.respond_to?(:routes) ? routes.routes : Array(routes)
      @mode = mode.to_s
      @root = root
      @dry_run = dry_run
      unless %w[inline summary both].include?(@mode)
        raise ArgumentError, "mode must be inline, summary, or both"
      end
    end

    def annotate_all
      Dir.glob(File.join(root, "app", "controllers", "**", "*_controller.rb")).sort.filter_map do |path|
        next if path.include?("/concerns/")

        annotate_file(path)
      end
    end

    def annotate_file(path, controller_path: nil)
      return Result.new(status: :skipped, path: path, message: "file not found") unless File.file?(path)

      raw = File.read(path, encoding: "UTF-8")
      crlf = raw.include?("\r\n")
      source = crlf ? raw.gsub("\r\n", "\n") : raw
      cleaned = strip_generated(source)

      parsed = Prism.parse(cleaned)
      found = find_controller_class(parsed.value)
      return Result.new(status: :skipped, path: path, message: "no controller class") unless found

      class_node, controller_name = found
      controller_path ||= derive_controller_path(path)
      selected = routes_for(controller_path)
      lines = cleaned.lines
      insertions = {}

      if summary_mode?
        index = summary_insert_index(lines, class_node)
        insertions[index] = summary_block(class_node, controller_name, selected) + [""]
      end

      if inline_mode?
        each_public_action(class_node) do |def_node, action|
          action_routes = selected.select { |route| route.action == action }
          next if action_routes.empty?

          index = def_node.location.start_line - 1
          indent = indentation(lines[index])
          insertions[index] = action_routes.map { |route| inline_comment(route, indent) }
        end
      end

      output = apply_insertions(lines, insertions).join
      output += "\n" unless output.end_with?("\n")
      output = output.gsub("\n", "\r\n") if crlf

      return Result.new(status: :unchanged, path: path) if output == raw
      return Result.new(status: :would_change, path: path) if @dry_run

      SourceFile.write_atomic(path, output)
      Result.new(status: :annotated, path: path)
    rescue StandardError => e
      Result.new(status: :error, path: path, message: e.message)
    end

    private

    def inline_mode?
      %w[inline both].include?(mode)
    end

    def summary_mode?
      %w[summary both].include?(mode)
    end

    def strip_generated(source)
      lines = source.lines
      without_summary = remove_summary_block(lines)
      without_summary.reject do |line|
        stripped = line.chomp
        stripped.match?(INLINE_PATTERN) || stripped.match?(SCAFFOLD_ROUTE_PATTERN)
      end.join
    end

    def remove_summary_block(lines)
      marker = lines.index { |line| line.match?(SUMMARY_MARKER) }
      return lines unless marker

      ending = marker
      ending += 1 while ending + 1 < lines.length && lines[ending + 1].match?(/\A\s*#/)

      delete = (marker..ending).to_a
      delete << ending + 1 if lines[ending + 1]&.strip&.empty?

      lines.each_with_index.reject { |_line, index| delete.include?(index) }.map(&:first)
    end

    def find_controller_class(node, namespace = [])
      case node
      when Prism::ProgramNode
        find_controller_class(node.statements, namespace)
      when Prism::StatementsNode
        node.body.each do |child|
          found = find_controller_class(child, namespace)
          return found if found
        end
        nil
      when Prism::ModuleNode
        find_controller_class(node.body, namespace + [node.name.to_s])
      when Prism::ClassNode
        full_name = (namespace + [node.name.to_s]).join("::")
        return [node, full_name] if node.name.to_s.end_with?("Controller")

        find_controller_class(node.body, namespace + [node.name.to_s])
      end
    end

    def each_public_action(class_node)
      body = class_node.body
      return unless body.is_a?(Prism::StatementsNode)

      visibility = :public
      body.body.each do |statement|
        if visibility_call?(statement)
          visibility = statement.name
          next
        end

        next unless statement.is_a?(Prism::DefNode)
        next unless statement.receiver.nil?
        next unless visibility == :public

        yield statement, statement.name.to_s
      end
    end

    def visibility_call?(node)
      return false unless node.is_a?(Prism::CallNode)
      return false unless node.receiver.nil?
      return false unless %i[private protected public].include?(node.name)

      node.arguments.nil?
    end

    def filters(class_node)
      body = class_node.body
      return [] unless body.is_a?(Prism::StatementsNode)

      body.body.filter_map do |statement|
        next unless statement.is_a?(Prism::CallNode)
        next unless statement.receiver.nil?
        next unless statement.name.to_s.match?(FILTER_PATTERN)

        statement.slice.strip.gsub(/\s+/, " ")
      end
    end

    def summary_insert_index(lines, class_node)
      index = class_node.location.start_line - 1

      while index.positive?
        previous = lines[index - 1].strip
        break if previous.empty?
        break unless previous.start_with?("#")
        break if previous.match?(MAGIC_COMMENT)

        index -= 1
      end

      index
    end

    def summary_block(class_node, controller_name, selected)
      parent = class_node.superclass&.slice&.strip || "(none)"
      filters = filters(class_node)
      ordered = ordered_routes(selected, class_node)

      lines = [
        "# == Controller Information",
        "#",
        "# Controller: #{controller_name}",
        "# Parent:     #{parent}",
        "#",
        "# Filters:"
      ]

      if filters.empty?
        lines << "#   (none)"
      else
        filters.each { |filter| lines << "#   #{filter}" }
      end

      lines << "#"
      lines << "# Routes:"

      if ordered.empty?
        lines << "#   (none)"
      else
        rows = [%w[Action Verb URI\ Pattern Helper]]
        ordered.each { |route| rows << [route.action, route.verb, route.path, route.helper.to_s] }
        widths = column_widths(rows)

        rows.each do |row|
          lines << "#   #{format_row(row, widths)}".rstrip
        end
      end

      lines << "#"
      lines
    end

    def ordered_routes(selected, class_node)
      action_order = []
      each_public_action(class_node) { |_node, action| action_order << action }

      grouped = selected.group_by(&:action)
      ordered = []
      action_order.each { |action| ordered.concat(grouped.delete(action) || []) }
      grouped.each_value { |routes| ordered.concat(routes) }
      ordered
    end

    def column_widths(rows)
      rows.transpose.map { |column| column.map { |value| value.to_s.length }.max || 0 }
    end

    def format_row(row, widths)
      row.each_with_index.map { |value, index| value.to_s.ljust(widths[index]) }.join("  ").rstrip
    end

    def inline_comment(route, indent)
      suffix = route.helper ? " (#{route.helper})" : ""
      "#{indent}# #{route.verb} #{route.path}#{suffix}"
    end

    def indentation(line)
      line.to_s[/\A[ \t]*/]
    end

    def apply_insertions(lines, insertions)
      result = []
      lines.each_with_index do |line, index|
        if (inserted = insertions[index])
          inserted.each do |new_line|
            result << (new_line.end_with?("\n") ? new_line : "#{new_line}\n")
          end
        end
        result << line
      end
      result
    end

    def routes_for(controller_path)
      return [] unless controller_path

      routes.select { |route| route.controller == controller_path }
    end

    def derive_controller_path(path)
      controllers_root = File.expand_path(File.join(root, "app", "controllers"))
      absolute = File.expand_path(path)
      prefix = "#{controllers_root}/"
      return nil unless absolute.start_with?(prefix)

      absolute.delete_prefix(prefix).sub(/_controller\.rb\z/, "")
    end
  end
end
