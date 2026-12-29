# frozen_string_literal: true

module AnnotateRails
  # Runtime reflection over ActiveRecord callback chains.
  # Adapted from annotate_callbacks (MIT), https://github.com/sloppybook/annotate_callbacks
  class CallbackInspector
    CallbackEntry = Struct.new(:type, :method_name, :options, :source, keyword_init: true)

    CALLBACK_TYPES = %w[
      initialize find touch validation
      save create update destroy
      commit rollback
    ].freeze

    INTERNAL_FILTER_PATTERNS = [
      /\Aautosave_associated_records_for_/
    ].freeze

    INTERNAL_BLOCK_PATHS = %w[
      active_record/associations/builder/
      active_record/timestamp
      active_record/transactions
      active_record/locking
    ].freeze

    INTERNAL_SOURCES = %w[
      ActiveRecord::AutosaveAssociation
      ActiveRecord::Timestamp
      ActiveRecord::Transactions
      ActiveRecord::Persistence
      ActiveRecord::AttributeMethods::Dirty
      ActiveRecord::Locking::Optimistic
      ActiveRecord::CounterCache
      ActiveRecord::Normalization
      ActiveModel::Attributes::Normalization
    ].freeze

    def initialize(model_class)
      @target = model_class
    end

    def callbacks
      CALLBACK_TYPES
        .flat_map { |type| extract_callbacks_for(type) }
        .reject { |callback| internal?(callback) }
    end

    private

    def extract_callbacks_for(type)
      method_name = "_#{type}_callbacks"
      return [] unless @target.respond_to?(method_name)

      @target.send(method_name).filter_map { |callback| build_callback_info(callback, type) }
    end

    def build_callback_info(callback, type)
      name = case callback.filter
             when Symbol then callback.filter.to_s
             when Proc then format_block(callback.filter)
             else return nil
             end

      CallbackEntry.new(
        type: "#{callback.kind}_#{type}",
        method_name: name,
        options: extract_options(callback),
        source: detect_source(callback.filter)
      )
    end

    def internal?(callback)
      internal_by_name?(callback) || internal_by_block_path?(callback) || internal_by_source?(callback)
    end

    def internal_by_name?(callback)
      INTERNAL_FILTER_PATTERNS.any? { |pattern| pattern.match?(callback.method_name) }
    end

    def internal_by_block_path?(callback)
      return false unless callback.method_name.start_with?("(block:")

      INTERNAL_BLOCK_PATHS.any? { |path| callback.method_name.include?(path) }
    end

    def internal_by_source?(callback)
      callback.source && INTERNAL_SOURCES.any? { |source| callback.source.start_with?(source) }
    end

    def detect_source(filter)
      return nil unless filter.is_a?(Symbol)
      return nil unless @target.method_defined?(filter) || @target.private_method_defined?(filter)

      owner = @target.instance_method(filter).owner
      owner == @target ? nil : owner.name
    rescue NameError
      nil
    end

    def extract_options(callback)
      if_conditions = extract_symbol_conditions(callback, :@if)
      unless_conditions = extract_symbol_conditions(callback, :@unless)

      parts = []
      parts << "if: #{if_conditions.join(", ")}" if if_conditions.any?
      parts << "unless: #{unless_conditions.join(", ")}" if unless_conditions.any?
      parts.empty? ? nil : parts.join(", ")
    end

    def extract_symbol_conditions(callback, instance_variable)
      (callback.instance_variable_get(instance_variable) || [])
        .select { |condition| condition.is_a?(Symbol) }
        .map { |condition| ":#{condition}" }
    end

    def format_block(proc_object)
      location = proc_object.source_location
      return "(block)" unless location

      path = if defined?(Rails) && Rails.respond_to?(:root) && Rails.root
        location[0].sub("#{Rails.root}/", "")
      else
        location[0]
      end

      "(block: #{path}:#{location[1]})"
    end
  end
end
