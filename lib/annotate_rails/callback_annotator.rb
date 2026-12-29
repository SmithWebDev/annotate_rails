# frozen_string_literal: true

require_relative "callback_inspector"
require_relative "source_file"

module AnnotateRails
  # Writes an effective-callback summary block above each model class.
  # Adapted from annotate_callbacks (MIT), https://github.com/sloppybook/annotate_callbacks
  class CallbackAnnotator
    ANNOTATION_START = "# == Callbacks =="
    ANNOTATION_END = "# == End Callbacks =="
    ANNOTATION_REGEX = /^#{Regexp.escape(ANNOTATION_START)}\n.*?^#{Regexp.escape(ANNOTATION_END)}\n\n?/m
    SCHEMA_START = /\A\s*# == Schema Information\s*\z/

    Result = Struct.new(:status, :path, :message, keyword_init: true)

    def annotate(model_class, file_path, callbacks: nil, dry_run: false)
      return Result.new(status: :skipped, path: file_path, message: "file not found") unless File.file?(file_path)

      callbacks ||= CallbackInspector.new(model_class).callbacks
      raw = File.read(file_path, encoding: "UTF-8")
      crlf = raw.include?("\r\n")
      source = crlf ? raw.gsub("\r\n", "\n") : raw
      cleaned = source.sub(ANNOTATION_REGEX, "")

      if callbacks.empty?
        return Result.new(status: :skipped, path: file_path) if cleaned == source
        return Result.new(status: :would_change, path: file_path) if dry_run

        write(file_path, cleaned, crlf)
        return Result.new(status: :removed, path: file_path)
      end

      insertion = insertion_index(cleaned)
      return Result.new(status: :skipped, path: file_path, message: "no class found") unless insertion

      lines = cleaned.lines
      block = annotation_lines(callbacks)
      block << "\n" unless lines[insertion]&.strip&.empty?
      lines.insert(insertion, *block)

      new_source = lines.join
      new_source += "\n" unless new_source.end_with?("\n")
      return Result.new(status: :unchanged, path: file_path) if new_source == source
      return Result.new(status: :would_change, path: file_path) if dry_run

      write(file_path, new_source, crlf)
      Result.new(status: :annotated, path: file_path)
    rescue StandardError => e
      Result.new(status: :error, path: file_path, message: e.message)
    end

    def annotate_all(root: Dir.pwd, dry_run: false)
      results = Hash.new { |hash, key| hash[key] = [] }

      models_by_file(root).each do |file_path, model_class|
        result = annotate(model_class, file_path, dry_run: dry_run)
        results[result.status] << file_path
      rescue StandardError => e
        results[:errors] << { file: file_path, error: e.message }
      end

      results
    end

    def remove(file_path)
      return Result.new(status: :skipped, path: file_path) unless File.file?(file_path)

      raw = File.read(file_path, encoding: "UTF-8")
      crlf = raw.include?("\r\n")
      source = crlf ? raw.gsub("\r\n", "\n") : raw
      cleaned = source.sub(ANNOTATION_REGEX, "")
      return Result.new(status: :skipped, path: file_path) if cleaned == source

      write(file_path, cleaned, crlf)
      Result.new(status: :removed, path: file_path)
    rescue StandardError => e
      Result.new(status: :error, path: file_path, message: e.message)
    end

    def remove_all(root: Dir.pwd)
      results = Hash.new { |hash, key| hash[key] = [] }

      Dir.glob(File.join(root, "app", "models", "**", "*.rb")).sort.each do |file_path|
        result = remove(file_path)
        results[result.status] << file_path
      end

      results
    end

    private

    def annotation_lines(callbacks)
      max_type_length = callbacks.map { |callback| callback.type.length }.max
      max_name_length = callbacks.map { |callback| format_name(callback).length }.max

      lines = [ANNOTATION_START, "#"]
      callbacks.each do |callback|
        entry = "#   %-#{max_type_length}s  %-#{max_name_length}s" % [callback.type, format_name(callback)]
        entry += "  #{callback.options}" if callback.options
        entry += "  [#{callback.source}]" if callback.source
        lines << entry.rstrip
      end
      lines << "#"
      lines << ANNOTATION_END
      lines.map { |line| "#{line}\n" }
    end

    def format_name(callback)
      callback.method_name.start_with?("(") ? callback.method_name : ":#{callback.method_name}"
    end

    def insertion_index(source)
      lines = source.lines
      class_line = class_line_index(lines)
      return nil unless class_line

      schema_start = find_schema_start(lines, class_line)
      if schema_start
        index = schema_start
        index += 1 while index + 1 < class_line && lines[index + 1].match?(/\A\s*#/)
        return index + 1
      end

      class_line
    end

    def class_line_index(lines)
      parsed = Prism.parse(lines.join)
      class_node = find_class(parsed.value)
      class_node ? class_node.location.start_line - 1 : nil
    rescue StandardError
      lines.index { |line| line.match?(/\A\s*(class|module)\s+/) }
    end

    def find_class(node)
      case node
      when Prism::ProgramNode
        find_class(node.statements)
      when Prism::StatementsNode
        node.body.each do |child|
          found = find_class(child)
          return found if found
        end
        nil
      when Prism::ModuleNode
        find_class(node.body)
      when Prism::ClassNode
        node
      end
    end

    def find_schema_start(lines, class_line)
      (class_line - 1).downto(0) do |index|
        return index if lines[index].match?(SCHEMA_START)
        break unless lines[index].match?(/\A\s*#/) || lines[index].strip.empty?
      end
      nil
    end

    def write(file_path, content, crlf)
      content = content.gsub("\n", "\r\n") if crlf
      content += "\n" unless content.end_with?("\n")
      SourceFile.write_atomic(file_path, content)
    end

    def models_by_file(root)
      model_root = File.expand_path(File.join(root, "app", "models"))
      models = if defined?(::ApplicationRecord)
        ::ApplicationRecord.descendants
      elsif defined?(::ActiveRecord::Base)
        ::ActiveRecord::Base.descendants
      else
        []
      end

      models.sort_by { |model| model.name.to_s }.each_with_object({}) do |model, result|
        next if model.abstract_class?
        next if model.name.nil?

        file_path = Object.const_source_location(model.name)&.first
        next unless file_path

        absolute = File.expand_path(file_path)
        next unless absolute.start_with?("#{model_root}/")

        result[absolute] ||= model
      end
    end
  end
end
