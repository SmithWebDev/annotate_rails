# frozen_string_literal: true

module AnnotateRails
  module Sections
    ORDER = %i[
      extends
      includes
      constants
      attrs
      enums
      associations
      validations
      callbacks
      scopes
      additional_config
      class_methods
      public_instance_methods
      protected_instance_methods
      private_instance_methods
    ].freeze

    LABELS = {
      extends: "extends ....................................................................",
      includes: "includes ...................................................................",
      constants: "constants ..................................................................",
      attrs: "attrs ......................................................................",
      enums: "enums ......................................................................",
      associations: "associations ...............................................................",
      validations: "validations ................................................................",
      callbacks: "callbacks ..................................................................",
      scopes: "scopes .....................................................................",
      additional_config: "additional config (accepts_nested_attribute_for, etc.) .....................",
      class_methods: "class methods ..............................................................",
      public_instance_methods: "public instance methods ....................................................",
      protected_instance_methods: "protected instance methods .................................................",
      private_instance_methods: "private instance methods ..................................................."
    }.freeze

    HEADER_PREFIXES = {
      "extends" => :extends,
      "includes" => :includes,
      "constants" => :constants,
      "attrs" => :attrs,
      "enums" => :enums,
      "associations" => :associations,
      "validations" => :validations,
      "callbacks" => :callbacks,
      "scopes" => :scopes,
      "additional config" => :additional_config,
      "class methods" => :class_methods,
      "public instance methods" => :public_instance_methods,
      "protected instance methods" => :protected_instance_methods,
      "private instance methods" => :private_instance_methods
    }.freeze

    HEADER_PATTERN = /\A(?<indent>[ \t]*)#[ \t]*(?<label>#{HEADER_PREFIXES.keys.map { |prefix| Regexp.escape(prefix) }.join("|")})\b/

    module_function

    def key_for_header(line)
      match = HEADER_PATTERN.match(line)
      return nil unless match

      HEADER_PREFIXES.find { |prefix, _key| match[:label].start_with?(prefix) }&.last
    end

    def header_line(key, indent = "  ")
      "#{indent}# #{LABELS.fetch(key)}"
    end
  end
end
