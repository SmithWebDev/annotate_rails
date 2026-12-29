# frozen_string_literal: true

require "set"
require_relative "sections"

module AnnotateRails
  class ModelOrganizer
    Result = Struct.new(:status, :source, :warnings, keyword_init: true)
    Entry = Struct.new(:section, :text, :leading, :blank_before, :line, :node, keyword_init: true)
    Visibility = Struct.new(:leading, :keyword, :blank_before, keyword_init: true)

    ASSOCIATION_MACROS = %w[
      belongs_to has_one has_many has_and_belongs_to_many
      has_one_attached has_many_attached has_rich_text
    ].freeze

    ATTR_MACROS = %w[
      attr_reader attr_writer attr_accessor attribute store store_accessor serialize
    ].freeze

    CALLBACK_PREFIXES = %w[
      before_ after_ around_ prepend_before_ append_before_
      skip_before_ skip_after_ skip_around_
    ].freeze

    METAPROGRAMMING = %i[class_eval module_eval define_method send const_set].freeze

    attr_reader :metadata, :section_order, :reorder_existing, :preserve_order_sensitive, :model_name

    def initialize(metadata:, section_order: Sections::ORDER, reorder_existing: true,
      preserve_order_sensitive: true, model_name: nil)
      @metadata = metadata
      @section_order = section_order.map(&:to_sym)
      @reorder_existing = reorder_existing
      @preserve_order_sensitive = preserve_order_sensitive
      @model_name = model_name
    end

    def organize(source)
      parsed = Prism.parse(source)
      class_node = find_class(parsed.value)
      return skipped(source, "target class not found") unless class_node

      body = class_node.body
      if body && !body.is_a?(Prism::StatementsNode)
        return skipped(source, "class body is not a simple statement list")
      end

      if !reorder_existing && body.is_a?(Prism::StatementsNode) && body.body.any?
        return organize_insert_only(source, class_node, source.lines)
      end

      source_lines = source.lines
      class_line_index = class_node.location.start_line - 1
      end_line_index = class_node.end_keyword_loc.start_line - 1

      if end_line_index == class_line_index
        return organize_one_line(source, source_lines, class_node, class_line_index)
      end

      body_first_index = class_line_index + 1
      body_end_index = end_line_index
      cursor_line = body_first_index + 1

      entries = []
      preamble = ""
      trailing = ""
      visibility = :public
      visibility_keywords = {}
      pending_sig = nil
      first_statement = true

      statements = body ? body.body : []
      statements.each do |statement|
        gap = source_lines[(cursor_line - 1)...(statement.location.start_line - 1)] || []
        leading = normalize_leading(filter_headers(gap))
        blank_before = gap.any? { |line| line.strip.empty? }

        if first_statement
          preamble = blank_before ? leading : ""
          first_statement = false
          leading = "" if blank_before
        end

        if visibility_call?(statement)
          visibility = statement.name
          visibility_keywords[visibility] ||= Visibility.new(
            leading: leading,
            keyword: visibility.to_s,
            blank_before: blank_before
          )
          cursor_line = statement.location.end_line + 1
          next
        end

        if sig_call?(statement)
          pending_sig = {
            text: source_lines[(statement.location.start_line - 1)...statement.location.end_line].join,
            leading: leading,
            blank_before: blank_before,
            line: statement.location.start_line,
            node: statement
          }
          cursor_line = statement.location.end_line + 1
          next
        end

        text = source_lines[(statement.location.start_line - 1)...statement.location.end_line].join

        if pending_sig
          text = pending_sig[:text] + text
          leading = merge_leading(pending_sig[:leading], leading)
          blank_before = pending_sig[:blank_before]
          pending_sig = nil
        end

        entries << Entry.new(
          section: classify(statement, visibility),
          text: text,
          leading: leading,
          blank_before: blank_before,
          line: statement.location.start_line,
          node: statement
        )

        cursor_line = statement.location.end_line + 1
      end

      trailing_gap = source_lines[(cursor_line - 1)...body_end_index] || []
      trailing = normalize_leading(filter_headers(trailing_gap))

      if statements.empty?
        preamble = normalize_leading(filter_headers(source_lines[body_first_index...body_end_index] || []))
        trailing = ""
      end

      warnings = order_sensitive_warnings(entries)
      if preserve_order_sensitive && warnings.any?
        return Result.new(status: :skipped, source: source, warnings: warnings)
      end

      class_line = source_lines[class_line_index]
      class_indent = class_line[/\A[ \t]*/]
      body_indent = detect_body_indent(source_lines, body_first_index, body_end_index, class_indent)
      body_output = build_body(entries, preamble, trailing, visibility_keywords, body_indent)

      new_source = (
        source_lines[0...body_first_index] +
        body_output.lines +
        source_lines[body_end_index..]
      ).join
      new_source += "\n" unless new_source.end_with?("\n")

      Result.new(
        status: new_source == source ? :unchanged : :organized,
        source: new_source,
        warnings: warnings
      )
    rescue StandardError => e
      Result.new(status: :skipped, source: source, warnings: ["organization failed: #{e.message}"])
    end

    private

    def skipped(source, warning)
      Result.new(status: :skipped, source: source, warnings: [warning])
    end

    def organize_one_line(source, source_lines, _class_node, class_line_index)
      class_line = source_lines[class_line_index]
      header = class_line.sub(/;?\s*end\s*\z/, "").rstrip
      indent = class_line[/\A[ \t]*/]
      body_indent = "#{indent}  "
      body_output = build_body([], "", "", {}, body_indent)

      new_class = "#{header}\n#{body_output}#{indent}end\n"
      new_source = (
        source_lines[0...class_line_index] +
        [new_class] +
        source_lines[(class_line_index + 1)..]
      ).join

      Result.new(
        status: new_source == source ? :unchanged : :organized,
        source: new_source,
        warnings: []
      )
    end

    def organize_insert_only(source, class_node, source_lines)
      class_line_index = class_node.location.start_line - 1
      end_line_index = class_node.end_keyword_loc.start_line - 1
      body_first_index = class_line_index + 1
      body_end_index = end_line_index

      body_lines = source_lines[body_first_index...body_end_index] || []
      cleaned_body_lines = body_lines.reject { |line| Sections.key_for_header(line) }
      cleaned_source = (
        source_lines[0...body_first_index] +
        cleaned_body_lines +
        source_lines[body_end_index..]
      ).join

      parsed = Prism.parse(cleaned_source)
      cleaned_class = find_class(parsed.value)
      return skipped(source, "target class not found") unless cleaned_class

      body = cleaned_class.body
      return skipped(source, "class body is not a simple statement list") unless body.is_a?(Prism::StatementsNode)

      cleaned_class_line_index = cleaned_class.location.start_line - 1
      cleaned_end_line_index = cleaned_class.end_keyword_loc.start_line - 1
      cleaned_body_first_index = cleaned_class_line_index + 1
      cleaned_body_end_index = cleaned_end_line_index

      class_line = cleaned_source.lines[cleaned_class_line_index]
      class_indent = class_line[/\A[ \t]*/]
      body_indent = detect_body_indent(
        cleaned_source.lines,
        cleaned_body_first_index,
        cleaned_body_end_index,
        class_indent
      )

      entries = []
      preamble = ""
      visibility = :public
      pending_sig = nil
      first_statement = true
      cursor_line = cleaned_body_first_index + 1

      body.body.each do |statement|
        gap = cleaned_source.lines[(cursor_line - 1)...(statement.location.start_line - 1)] || []
        leading = normalize_leading(filter_headers(gap))
        blank_before = gap.any? { |line| line.strip.empty? }

        if first_statement
          preamble = blank_before ? leading : ""
          first_statement = false
          leading = "" if blank_before
        end

        if visibility_call?(statement)
          visibility = statement.name
          entries << Entry.new(
            section: visibility_section(visibility),
            text: cleaned_source.lines[(statement.location.start_line - 1)...statement.location.end_line].join,
            leading: leading,
            blank_before: blank_before,
            line: statement.location.start_line,
            node: statement
          )
          cursor_line = statement.location.end_line + 1
          next
        end

        if sig_call?(statement)
          pending_sig = {
            text: cleaned_source.lines[(statement.location.start_line - 1)...statement.location.end_line].join,
            leading: leading,
            blank_before: blank_before,
            line: statement.location.start_line,
            node: statement
          }
          cursor_line = statement.location.end_line + 1
          next
        end

        text = cleaned_source.lines[(statement.location.start_line - 1)...statement.location.end_line].join

        if pending_sig
          text = pending_sig[:text] + text
          leading = merge_leading(pending_sig[:leading], leading)
          blank_before = pending_sig[:blank_before]
          pending_sig = nil
        end

        entries << Entry.new(
          section: classify(statement, visibility),
          text: text,
          leading: leading,
          blank_before: blank_before,
          line: statement.location.start_line,
          node: statement
        )

        cursor_line = statement.location.end_line + 1
      end

      if pending_sig
        entries << Entry.new(
          section: :additional_config,
          text: pending_sig[:text],
          leading: pending_sig[:leading],
          blank_before: pending_sig[:blank_before],
          line: pending_sig[:line],
          node: pending_sig[:node]
        )
      end

      trailing_gap = cleaned_source.lines[(cursor_line - 1)...cleaned_body_end_index] || []
      trailing = normalize_leading(filter_headers(trailing_gap))

      body_output = build_insert_only_body(entries, preamble, trailing, body_indent)
      new_source = (
        source_lines[0...body_first_index] +
        body_output.lines +
        source_lines[body_end_index..]
      ).join
      new_source += "\n" unless new_source.end_with?("\n")

      Result.new(
        status: new_source == source ? :unchanged : :organized,
        source: new_source,
        warnings: []
      )
    rescue StandardError => e
      Result.new(status: :skipped, source: source, warnings: ["insert-only organization failed: #{e.message}"])
    end

    def build_insert_only_body(entries, preamble, trailing, indent)
      entries_by_section = entries.group_by(&:section)
      generated = {
        associations: generated_associations(entries_by_section[:associations] || [], indent),
        validations: generated_validations(entries_by_section[:validations] || [], indent)
      }

      first_index = {}
      last_index = {}
      entries.each_with_index do |entry, index|
        first_index[entry.section] ||= index
        last_index[entry.section] = index
      end

      order = section_order + (Sections::ORDER - section_order)
      generated_only = order.select do |section|
        generated[section]&.any? && (entries_by_section[section].nil? || entries_by_section[section].empty?)
      end

      generated_before = Hash.new { |hash, key| hash[key] = [] }
      generated_at_end = []
      generated_only.each do |section|
        later_section = order[(order.index(section) + 1)..].to_a.find do |candidate|
          first_index.key?(candidate)
        end

        if later_section
          generated_before[first_index[later_section]] << section
        else
          generated_at_end << section
        end
      end

      out = []
      out.concat(preamble.lines) unless preamble.empty?

      entries.each_with_index do |entry, index|
        generated_before[index].each do |section|
          append_generated_section(out, section, generated[section], indent)
        end

        if first_index[entry.section] == index
          ensure_blank(out)
          out << "#{indent}# #{Sections::LABELS.fetch(entry.section)}\n"
        elsif entry.blank_before
          ensure_blank(out)
        end

        out.concat(entry.leading.lines) unless entry.leading.empty?
        out.concat(entry.text.lines)

        next unless last_index[entry.section] == index

        generated[entry.section]&.each { |line| out << line }
      end

      generated_at_end.each do |section|
        append_generated_section(out, section, generated[section], indent)
      end

      unless trailing.empty?
        ensure_blank(out)
        out.concat(trailing.lines)
      end

      out.pop while out.any? && out.last.strip.empty?
      out.join
    end

    def append_generated_section(out, section, lines, indent)
      ensure_blank(out)
      out << "#{indent}# #{Sections::LABELS.fetch(section)}\n"
      out.concat(lines)
      out << "\n" unless lines.last&.strip&.empty?
    end

    def detect_body_indent(source_lines, body_first_index, body_end_index, class_indent)
      first = source_lines[body_first_index...body_end_index].to_a.find { |line| !line.strip.empty? }
      first ? first[/\A[ \t]*/] : "#{class_indent}  "
    end

    def find_class(node, namespace = [])
      case node
      when Prism::ProgramNode
        find_class(node.statements, namespace)
      when Prism::StatementsNode
        node.body.each do |child|
          found = find_class(child, namespace)
          return found if found
        end
        nil
      when Prism::ModuleNode
        find_class(node.body, namespace + [node.name.to_s])
      when Prism::ClassNode
        full_name = (namespace + [node.name.to_s]).join("::")
        return node if model_name.nil? || full_name == model_name || node.name.to_s == model_name

        find_class(node.body, namespace + [node.name.to_s])
      end
    end

    def classify(statement, visibility)
      case statement
      when Prism::SingletonClassNode
        :class_methods
      when Prism::DefNode
        statement.receiver ? :class_methods : visibility_section(visibility)
      when Prism::CallNode
        classify_call(statement, visibility)
      else
        if constant_write?(statement)
          :constants
        else
          :additional_config
        end
      end
    end

    def classify_call(statement, visibility)
      return :additional_config unless statement.receiver.nil?

      name = statement.name.to_s

      case name
      when "extend"
        :extends
      when "include", "prepend"
        :includes
      when "enum"
        :enums
      when "scope"
        :scopes
      when "validate", "validates"
        :validations
      when *ASSOCIATION_MACROS
        :associations
      when *ATTR_MACROS
        :attrs
      when "private"
        statement.arguments.nil? ? visibility_section(visibility) : :private_instance_methods
      when "protected"
        statement.arguments.nil? ? visibility_section(visibility) : :protected_instance_methods
      when "public"
        statement.arguments.nil? ? visibility_section(visibility) : :public_instance_methods
      else
        if name.start_with?("validates_")
          :validations
        elsif CALLBACK_PREFIXES.any? { |prefix| name.start_with?(prefix) }
          :callbacks
        else
          :additional_config
        end
      end
    end

    def visibility_section(visibility)
      case visibility
      when :protected
        :protected_instance_methods
      when :private
        :private_instance_methods
      else
        :public_instance_methods
      end
    end

    def constant_write?(node)
      node.type.to_s.match?(/\Aconstant.*write_node\z/)
    end

    def visibility_call?(node)
      return false unless node.is_a?(Prism::CallNode)
      return false unless node.receiver.nil?
      return false unless %i[private protected public].include?(node.name)

      node.arguments.nil?
    end

    def sig_call?(node)
      node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == :sig
    end

    def filter_headers(lines)
      lines.reject { |line| Sections.key_for_header(line) }
    end

    def normalize_leading(lines)
      result = []
      lines.each do |line|
        if line.strip.empty?
          result << "\n" unless result.empty? || result.last.strip.empty?
        else
          result << line
        end
      end

      result.shift while result.first&.strip&.empty?
      result.pop while result.last&.strip&.empty?
      result.join
    end

    def merge_leading(first, second)
      normalize_leading("#{first}#{second}".lines)
    end

    def build_body(entries, preamble, trailing, visibility_keywords, indent)
      out = []
      out.concat(preamble.lines) unless preamble.empty?

      order = section_order + (Sections::ORDER - section_order)
      entries_by_section = entries.group_by(&:section)

      order.each do |section|
        section_entries = entries_by_section[section] || []
        generated = generated_lines(section, entries_by_section, indent)

        ensure_blank(out)
        out << "#{indent}# #{Sections::LABELS.fetch(section)}\n"
        append_visibility(out, section, section_entries, visibility_keywords, indent)

        section_entries.each_with_index do |entry, index|
          ensure_blank(out) if index.positive? && entry.blank_before
          out.concat(entry.leading.lines) unless entry.leading.empty?
          out.concat(entry.text.lines)
        end

        generated.each { |line| out << line }

        if section == :class_methods && section_entries.empty?
          out << "#{indent}class << self\n"
          out << "#{indent}end\n"
        end
      end

      unless trailing.empty?
        ensure_blank(out)
        out.concat(trailing.lines)
      end

      out.pop while out.any? && out.last.strip.empty?
      out.join
    end

    def append_visibility(out, section, entries, visibility_keywords, indent)
      return if entries.empty?

      key = case section
            when :public_instance_methods then :public
            when :protected_instance_methods then :protected
            when :private_instance_methods then :private
            end
      return unless key

      visibility = visibility_keywords[key]
      return unless visibility

      out.concat(visibility.leading.lines) unless visibility.leading.empty?
      out << "#{indent}#{visibility.keyword}\n"
      out << "\n"
    end

    def ensure_blank(lines)
      lines << "\n" unless lines.empty? || lines.last.strip.empty?
    end

    def generated_lines(section, entries_by_section, indent)
      case section
      when :associations
        generated_associations(entries_by_section[:associations] || [], indent)
      when :validations
        generated_validations(entries_by_section[:validations] || [], indent)
      else
        []
      end
    end

    def generated_associations(entries, indent)
      existing = entries.flat_map do |entry|
        entry.text.scan(/\b(?:#{ASSOCIATION_MACROS.join("|")})\s+:([a-z_][a-z0-9_]*)/).flatten
      end.to_set

      metadata.associations.filter_map do |line|
        name = line[/:(\w+)/, 1]
        next if existing.include?(name)

        existing << name
        "#{indent}#{line}\n"
      end
    end

    def generated_validations(entries, indent)
      text = entries.map(&:text).join("\n")
      presence = Set.new
      lengths = Set.new

      text.scan(/validates\s+:([a-z_][a-z0-9_]*)[^\n]*presence\s*:\s*true/) { |match| presence << match[0] }
      text.scan(/validates_presence_of\s+:([a-z_][a-z0-9_]*)/) { |match| presence << match[0] }
      text.scan(/validates\s+:([a-z_][a-z0-9_]*)[^\n]*length\s*:\s*\{[^}]*maximum\s*:\s*(\d+)/) do |column, maximum|
        lengths << [column, maximum.to_i]
      end
      text.scan(/validates_length_of\s+:([a-z_][a-z0-9_]*)[^\n]*maximum\s*:\s*(\d+)/) do |column, maximum|
        lengths << [column, maximum.to_i]
      end

      lines = []
      metadata.validations.each do |line|
        column = line[/:(\w+)/, 1]
        if line.include?("presence: true")
          next if presence.include?(column)

          presence << column
        elsif line.include?("length:")
          maximum = line[/maximum:\s*(\d+)/, 1].to_i
          next if lengths.include?([column, maximum])

          lengths << [column, maximum]
        end
        lines << "#{indent}#{line}\n"
      end
      lines
    end

    def order_sensitive_warnings(entries)
      warnings = []
      definitions = definition_map(entries)
      order = section_order + (Sections::ORDER - section_order)
      indexes = order.each_with_index.to_h

      entries.each do |entry|
        next if method_entry?(entry)

        if metaprogramming_entry?(entry)
          warnings << "#{entry.section} at line #{entry.line} uses metaprogramming; reordering is not safe"
          next
        end

        references_for(entry).each do |name|
          definition = definitions[name]
          next unless definition
          next unless indexes[definition.section].to_i > indexes[entry.section].to_i
          next unless definition.line < entry.line

          warnings << "`#{name}` is defined in #{definition.section} (line #{definition.line}) " \
            "but referenced by #{entry.section} (line #{entry.line}); reordering would move the definition after the reference"
        end
      end

      warnings.uniq
    end

    def method_entry?(entry)
      entry.node.is_a?(Prism::DefNode) || entry.node.is_a?(Prism::SingletonClassNode)
    end

    def metaprogramming_entry?(entry)
      node = entry.node
      node.is_a?(Prism::CallNode) && METAPROGRAMMING.include?(node.name)
    end

    def definition_map(entries)
      definitions = {}

      entries.each do |entry|
        node = entry.node
        case node
        when Prism::DefNode
          definitions[node.name.to_s] ||= entry if node.receiver
        when Prism::SingletonClassNode
          body = node.body
          next unless body.is_a?(Prism::StatementsNode)

          body.body.each do |child|
            definitions[child.name.to_s] ||= entry if child.is_a?(Prism::DefNode) && child.receiver.nil?
          end
        when Prism::CallNode
          case node.name
          when :const_set
            argument = node.arguments&.arguments&.first
            definitions[argument.unescaped] ||= entry if argument.is_a?(Prism::SymbolNode)
          when :class_attribute, :mattr_accessor, :mattr_reader
            node.arguments&.arguments&.each do |argument|
              definitions[argument.unescaped] ||= entry if argument.is_a?(Prism::SymbolNode)
            end
          end
        else
          definitions[node.name.to_s] ||= entry if constant_write?(node) && node.respond_to?(:name)
        end
      end

      definitions
    end

    def references_for(entry)
      names = []
      collect_references(entry.node, names)
      names.uniq
    end

    def collect_references(node, names)
      case node
      when Prism::DefNode, Prism::BlockNode, Prism::LambdaNode
        nil
      when Prism::CallNode
        names << node.name.to_s if node.receiver.nil?
        collect_references(node.receiver, names) if node.receiver
        node.arguments&.arguments&.each { |argument| collect_references(argument, names) }
      when Prism::ConstantReadNode, Prism::ConstantPathNode
        names << node.name.to_s
      else
        node.compact_child_nodes.each { |child| collect_references(child, names) } if node.respond_to?(:compact_child_nodes)
      end
    end
  end
end
