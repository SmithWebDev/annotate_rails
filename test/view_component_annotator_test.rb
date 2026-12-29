# frozen_string_literal: true

require "test_helper"

class ViewComponentAnnotatorTest < Minitest::Test
  Metadata = AnnotateRails::ViewComponentInspector::Metadata
  Slot = AnnotateRails::ViewComponentInspector::Slot
  Param = AnnotateRails::ViewComponentInspector::Param
  PreviewInfo = AnnotateRails::ViewComponentInspector::PreviewInfo
  Site = AnnotateRails::ViewComponentCallSites::Site
  FakeComponent = Struct.new(:name)

  def metadata
    Metadata.new(
      name: "ButtonComponent",
      parent: "ViewComponent::Base",
      template: "app/components/button_component.html.erb",
      collection: :button,
      slots: [
        Slot.new(name: "icon", collection: false, types: []),
        Slot.new(name: "actions", collection: true, types: [])
      ],
      params: [
        Param.new(name: "label", kind: :keyreq, default: nil),
        Param.new(name: "variant", kind: :key, default: ":primary")
      ],
      previews: [
        PreviewInfo.new(path: "test/components/previews/button_component_preview.rb", examples: %w[default with_icon])
      ]
    )
  end

  def with_component(source = component_source)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "app/components/button_component.rb")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, source)

      annotator = AnnotateRails::ViewComponentAnnotator.new(root: dir)
      yield path, annotator
    end
  end

  def component_source
    <<~RUBY
      # frozen_string_literal: true

      class ButtonComponent < ViewComponent::Base
        def call
        end
      end
    RUBY
  end

  def test_writes_summary_block
    sites = [Site.new(file: "app/views/pages/home.html.erb", line: 12)]

    with_component do |path, annotator|
      result = annotator.annotate(
        FakeComponent.new("ButtonComponent"),
        path,
        metadata: metadata,
        call_sites: sites
      )

      assert_equal :annotated, result.status
      content = File.read(path)

      assert_includes content, "# == Component Information"
      assert_includes content, "# Component:  ButtonComponent"
      assert_includes content, "# Parent:     ViewComponent::Base"
      assert_includes content, "# Template:   app/components/button_component.html.erb"
      assert_includes content, "# Collection: :button"
      assert_includes content, "# Slots:"
      assert_includes content, "renders_one  :icon"
      assert_includes content, "renders_many :actions"
      assert_includes content, "# Params:"
      assert_includes content, "label:"
      assert_includes content, "variant: :primary"
      assert_includes content, "# Previews:"
      assert_includes content, "button_component_preview.rb (default, with_icon)"
      assert_includes content, "# Call sites:"
      assert_includes content, "app/views/pages/home.html.erb:12"
      assert content.index("frozen_string_literal") < content.index("# == Component Information")
      assert content.index("# == Component Information") < content.index("class ButtonComponent")
    end
  end

  def test_is_idempotent
    with_component do |path, annotator|
      annotator.annotate(
        FakeComponent.new("ButtonComponent"),
        path,
        metadata: metadata,
        call_sites: [Site.new(file: "app/views/pages/home.html.erb", line: 12)]
      )
      first = File.read(path)
      second = annotator.annotate(
        FakeComponent.new("ButtonComponent"),
        path,
        metadata: metadata,
        call_sites: [Site.new(file: "app/views/pages/home.html.erb", line: 12)]
      )

      assert_equal :unchanged, second.status
      assert_equal first, File.read(path)
    end
  end

  def test_dry_run_does_not_write
    with_component do |path, annotator|
      annotator = AnnotateRails::ViewComponentAnnotator.new(
        root: File.dirname(File.dirname(File.dirname(path))),
        dry_run: true
      )
      result = annotator.annotate(
        FakeComponent.new("ButtonComponent"),
        path,
        metadata: metadata,
        call_sites: []
      )

      assert_equal :would_change, result.status
      assert_equal component_source, File.read(path)
    end
  end

  def test_omits_call_sites_when_not_scanned
    with_component do |path, annotator|
      annotator.annotate(FakeComponent.new("ButtonComponent"), path, metadata: metadata, call_sites: nil)

      refute_includes File.read(path), "# Call sites:"
    end
  end

  def test_shows_none_when_scan_returns_empty
    with_component do |path, annotator|
      annotator.annotate(FakeComponent.new("ButtonComponent"), path, metadata: metadata, call_sites: [])

      assert_includes File.read(path), "(none found in ERB templates)"
    end
  end

  def test_caps_call_sites
    sites = [
      Site.new(file: "app/views/a.html.erb", line: 1),
      Site.new(file: "app/views/b.html.erb", line: 2)
    ]

    with_component do |path, annotator|
      annotator.annotate(
        FakeComponent.new("ButtonComponent"),
        path,
        metadata: metadata,
        call_sites: sites,
        max_call_sites: 1
      )

      content = File.read(path)
      assert_includes content, "app/views/a.html.erb:1"
      assert_includes content, "(1 more)"
      refute_includes content, "app/views/b.html.erb:2"
    end
  end
end
