# frozen_string_literal: true

require "test_helper"

class CallbackInspectorTest < Minitest::Test
  CallbackStub = Struct.new(:filter, :kind, keyword_init: true) do
    def initialize(filter:, kind:, if_conditions: [], unless_conditions: [])
      super(filter: filter, kind: kind)
      @if = Array(if_conditions)
      @unless = Array(unless_conditions)
    end
  end

  def build_model(callback_chains)
    klass = Class.new
    callback_chains.each do |type, callbacks|
      klass.define_singleton_method("_#{type}_callbacks") { callbacks }
    end
    klass
  end

  def test_extracts_symbol_callbacks
    model = build_model(
      "save" => [
        CallbackStub.new(filter: :normalize_name, kind: :before),
        CallbackStub.new(filter: :update_cache, kind: :after)
      ]
    )

    callbacks = AnnotateRails::CallbackInspector.new(model).callbacks

    assert_equal 2, callbacks.length
    assert_equal "before_save", callbacks[0].type
    assert_equal "normalize_name", callbacks[0].method_name
    assert_equal "after_save", callbacks[1].type
  end

  def test_extracts_symbol_conditions
    model = build_model(
      "save" => [
        CallbackStub.new(filter: :do_thing, kind: :before, if_conditions: [:active?, proc {}], unless_conditions: [:draft?])
      ]
    )

    callback = AnnotateRails::CallbackInspector.new(model).callbacks.first

    assert_equal "if: :active?, unless: :draft?", callback.options
  end

  def test_filters_internal_callbacks
    model = build_model(
      "save" => [
        CallbackStub.new(filter: :autosave_associated_records_for_posts, kind: :before),
        CallbackStub.new(filter: :normalize_name, kind: :before)
      ]
    )

    callbacks = AnnotateRails::CallbackInspector.new(model).callbacks

    assert_equal ["normalize_name"], callbacks.map(&:method_name)
  end

  def test_block_callback_shows_source_location
    model = build_model(
      "create" => [CallbackStub.new(filter: -> {}, kind: :after)]
    )

    callback = AnnotateRails::CallbackInspector.new(model).callbacks.first

    assert_match(/\(block: .+:\d+\)/, callback.method_name)
  end
end
