# frozen_string_literal: true

require_relative "route_mapper"
require_relative "controller_annotator"
require_relative "callback_annotator"
require_relative "model_metadata"
require_relative "model_organizer"
require_relative "view_component_inspector"
require_relative "view_component_annotator"
require_relative "view_component_call_sites"
require_relative "source_file"

module AnnotateRails
  module Modules
    Result = Struct.new(:name, :status, :messages, keyword_init: true)

    class Base
      attr_reader :runner

      def initialize(runner)
        @runner = runner
      end

      def run
        raise NotImplementedError
      end

      private

      def result(status, messages = [])
        Result.new(name: self.class::NAME, status: status, messages: messages)
      end
    end

    class Models < Base
      NAME = :models

      def run
        return result(:skipped, ["dry run is not supported for annotaterb modules"]) if runner.dry_run?

        AnnotateRb::Runner.run(["models"])
        result(:annotated, ["annotaterb models completed"])
      rescue StandardError => e
        result(:error, [e.message])
      end
    end

    class Routes < Base
      NAME = :routes

      def run
        return result(:skipped, ["dry run is not supported for annotaterb modules"]) if runner.dry_run?

        AnnotateRb::Runner.run(["routes"])
        result(:annotated, ["annotaterb routes completed"])
      rescue StandardError => e
        result(:error, [e.message])
      end
    end

    class Controllers < Base
      NAME = :controllers

      def run
        runner.reload_routes!
        annotator = AnnotateRails::ControllerAnnotator.new(
          routes: AnnotateRails::RouteMapper.new.routes,
          mode: runner.config.controller_annotations,
          root: runner.root,
          dry_run: runner.dry_run?
        )
        results = annotator.annotate_all
        messages = results.map { |item| "#{item.status}: #{item.path}" }

        status = if results.any? { |item| item.status == :error }
          :error
        elsif results.any? { |item| item.status == :would_change }
          :would_change
        elsif results.all? { |item| item.status == :unchanged }
          :unchanged
        else
          :annotated
        end

        result(status, messages)
      rescue StandardError => e
        result(:error, [e.message])
      end
    end

    class Callbacks < Base
      NAME = :callbacks

      def run
        results = AnnotateRails::CallbackAnnotator.new.annotate_all(
          root: runner.root,
          dry_run: runner.dry_run?
        )
        messages = results.flat_map do |status, paths|
          paths.map { |path| "#{status}: #{path}" }
        end

        status = if results[:errors].any?
          :error
        elsif results[:would_change].any?
          :would_change
        elsif results[:annotated].empty? && results[:removed].empty?
          :unchanged
        else
          :annotated
        end

        result(status, messages)
      rescue StandardError => e
        result(:error, [e.message])
      end
    end

    class ViewComponents < Base
      NAME = :view_components

      def run
        unless defined?(::ViewComponent::Base)
          return result(:skipped, ["ViewComponent is not installed; view_components module skipped"])
        end

        components = AnnotateRails::ViewComponentInspector.components(
          root: runner.root,
          skip: runner.config.view_component_skip
        )
        return result(:unchanged, ["no view components found"]) if components.empty?

        call_site_result = if runner.config.view_component_call_sites?
          AnnotateRails::ViewComponentCallSites.new(
            root: runner.root,
            known_components: components.map(&:name)
          ).scan
        end

        annotator = AnnotateRails::ViewComponentAnnotator.new(
          root: runner.root,
          dry_run: runner.dry_run?
        )
        results = annotator.annotate_all(
          components: components,
          call_sites: call_site_result&.available ? call_site_result.sites : nil,
          max_call_sites: runner.config.max_view_component_call_sites
        )

        messages = results.map { |item| "#{item.status}: #{item.path}" }
        messages << call_site_result.message if call_site_result && !call_site_result.available

        status = if results.any? { |item| item.status == :error }
          :error
        elsif results.any? { |item| item.status == :would_change }
          :would_change
        elsif results.all? { |item| item.status == :unchanged }
          :unchanged
        else
          :annotated
        end

        result(status, messages)
      rescue StandardError => e
        result(:error, [e.message])
      end
    end

    class Organize < Base
      NAME = :organize

      def run
        messages = []
        would_change = false

        runner.models.each do |model, path|
          metadata = AnnotateRails::ModelMetadata.for(model)
          organizer = AnnotateRails::ModelOrganizer.new(
            metadata: metadata,
            section_order: runner.config.section_order,
            reorder_existing: runner.config.reorder_existing?,
            preserve_order_sensitive: runner.config.preserve_order_sensitive?,
            model_name: model.name
          )

          source = File.read(path)
          organized = organizer.organize(source)

          case organized.status
          when :organized
            if runner.dry_run?
              would_change = true
              messages << "would organize: #{path}"
            else
              runner.backup.save(path, source) if runner.config.backup?
              AnnotateRails::SourceFile.write_atomic(path, organized.source)
              messages << "organized: #{path}"
            end
          when :skipped
            messages << "skipped: #{path} (#{organized.warnings.join("; ")})"
          when :unchanged
            messages << "unchanged: #{path}" if runner.verbose?
          end
        end

        status = if would_change
          :would_change
        elsif messages.any? { |message| message.start_with?("skipped:") }
          :partial
        elsif messages.empty?
          :unchanged
        else
          :organized
        end

        result(status, messages)
      rescue StandardError => e
        result(:error, [e.message])
      end
    end
  end
end
