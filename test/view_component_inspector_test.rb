# frozen_string_literal: true

require "test_helper"
require "view_component"

class ViewComponentInspectorTest < Minitest::Test
  def test_builds_metadata_for_a_component
    Dir.mktmpdir do |dir|
      component_path = File.join(dir, "app/components/zz_inspector_button_component.rb")
      template_path = File.join(dir, "app/components/zz_inspector_button_component.html.erb")
      FileUtils.mkdir_p(File.dirname(component_path))
      File.write(template_path, "<button></button>")
      File.write(component_path, <<~RUBY)
        class ZzInspectorButtonComponent < ViewComponent::Base
          renders_one :icon
          renders_many :actions
          with_collection_parameter :button

          def initialize(label:, variant: :primary)
            @label = label
            @variant = variant
          end
        end
      RUBY

      load component_path
      metadata = AnnotateRails::ViewComponentInspector.new(
        ZzInspectorButtonComponent,
        root: dir
      ).metadata

      assert_equal "ZzInspectorButtonComponent", metadata.name
      assert_equal "ViewComponent::Base", metadata.parent
      assert_equal "app/components/zz_inspector_button_component.html.erb", metadata.template
      assert_equal :button, metadata.collection
      assert_equal %w[actions icon], metadata.slots.map(&:name)
      refute metadata.slots.find { |slot| slot.name == "icon" }.collection
      assert metadata.slots.find { |slot| slot.name == "actions" }.collection

      params = metadata.params.map { |param| [param.name, param.kind, param.default] }
      assert_includes params, ["label", :keyreq, nil]
      assert_includes params, ["variant", :key, ":primary"]
    ensure
      Object.send(:remove_const, :ZzInspectorButtonComponent) if defined?(ZzInspectorButtonComponent)
    end
  end

  def test_skip_list_excludes_components
    Dir.mktmpdir do |dir|
      component_path = File.join(dir, "app/components/zz_skipped_component.rb")
      FileUtils.mkdir_p(File.dirname(component_path))
      File.write(component_path, <<~RUBY)
        class ZzSkippedComponent < ViewComponent::Base
          def call
          end
        end
      RUBY

      load component_path
      components = AnnotateRails::ViewComponentInspector.components(
        root: dir,
        skip: ["ZzSkippedComponent"]
      )

      refute_includes components, ZzSkippedComponent
    ensure
      Object.send(:remove_const, :ZzSkippedComponent) if defined?(ZzSkippedComponent)
    end
  end
end
