# frozen_string_literal: true

require "test_helper"

class ConfigTest < Minitest::Test
  def test_defaults
    config = AnnotateRails::Config.new(File.join(Dir.mktmpdir, "missing.yml"))

    assert config.enabled?(:models)
    assert config.enabled?(:organize)
    assert_equal "inline", config.controller_annotations
    assert config.reorder_existing?
    assert config.preserve_order_sensitive?
    assert config.backup?
    assert_equal AnnotateRails::Sections::ORDER, config.section_order
  end

  def test_overrides
    Dir.mktmpdir do |dir|
      path = File.join(dir, ".annotate_rails.yml")
      File.write(path, <<~YAML)
        modules:
          models: false
          callbacks: true
        controller_annotations: both
        organize:
          reorder_existing: false
          backup_limit: 3
          section_order:
            - includes
            - associations
      YAML

      config = AnnotateRails::Config.new(path)

      refute config.enabled?(:models)
      assert config.enabled?(:routes)
      assert_equal "both", config.controller_annotations
      refute config.reorder_existing?
      assert_equal 3, config.backup_limit
      assert_equal %i[includes associations], config.section_order
    end
  end

  def test_rejects_unknown_controller_mode
    Dir.mktmpdir do |dir|
      path = File.join(dir, ".annotate_rails.yml")
      File.write(path, "controller_annotations: loud\n")

      error = assert_raises(AnnotateRails::ConfigError) { AnnotateRails::Config.new(path) }
      assert_match(/controller_annotations/, error.message)
    end
  end

  def test_rejects_unknown_module
    Dir.mktmpdir do |dir|
      path = File.join(dir, ".annotate_rails.yml")
      File.write(path, "modules:\n  views: true\n")

      error = assert_raises(AnnotateRails::ConfigError) { AnnotateRails::Config.new(path) }
      assert_match(/views/, error.message)
    end
  end

  def test_view_components_is_default_off
    config = AnnotateRails::Config.new(File.join(Dir.mktmpdir, "missing.yml"))

    refute config.enabled?(:view_components)
    assert config.view_component_call_sites?
    assert_equal 20, config.max_view_component_call_sites
    assert_equal [], config.view_component_skip
  end

  def test_view_components_overrides
    Dir.mktmpdir do |dir|
      path = File.join(dir, ".annotate_rails.yml")
      File.write(path, <<~YAML)
        modules:
          view_components: true
        view_components:
          call_sites: false
          max_call_sites: 5
          skip:
            - ApplicationComponent
      YAML

      config = AnnotateRails::Config.new(path)

      assert config.enabled?(:view_components)
      refute config.view_component_call_sites?
      assert_equal 5, config.max_view_component_call_sites
      assert_equal ["ApplicationComponent"], config.view_component_skip
    end
  end

  def test_rejects_invalid_view_component_settings
    Dir.mktmpdir do |dir|
      path = File.join(dir, ".annotate_rails.yml")
      File.write(path, "view_components:\n  call_sites: sometimes\n")

      error = assert_raises(AnnotateRails::ConfigError) { AnnotateRails::Config.new(path) }
      assert_match(/call_sites/, error.message)
    end
  end

  def test_section_order_setter_rejects_unknown_and_duplicate_keys
    config = AnnotateRails::Config.new(File.join(Dir.mktmpdir, "missing.yml"))

    assert_raises(AnnotateRails::ConfigError) do
      config.section_order = %i[extends nope]
    end

    assert_raises(AnnotateRails::ConfigError) do
      config.section_order = %i[extends extends]
    end
  end

  def test_save_preserves_comments_and_other_keys
    Dir.mktmpdir do |dir|
      path = File.join(dir, ".annotate_rails.yml")
      order = AnnotateRails::Sections::ORDER.reverse
      File.write(path, <<~YAML)
        # top comment
        modules:
          organize: true

        organize:
          reorder_existing: true
          # keep this comment
          section_order:
            - extends
            - includes

        controller_annotations: inline
      YAML

      config = AnnotateRails::Config.new(path)
      config.section_order = order
      config.save

      content = File.read(path)
      assert_includes content, "# top comment"
      assert_includes content, "# keep this comment"
      assert_includes content, "reorder_existing: true"
      assert_includes content, "controller_annotations: inline"
      assert_includes content, "- private_instance_methods"
      assert_equal order, AnnotateRails::Config.new(path).section_order

      backups = Dir.glob(File.join(dir, ".annotate_rails/backups/config/**/*.yml"))
      assert backups.any?
    end
  end

  def test_save_creates_the_config_file
    Dir.mktmpdir do |dir|
      path = File.join(dir, ".annotate_rails.yml")
      order = AnnotateRails::Sections::ORDER.reverse

      config = AnnotateRails::Config.new(path)
      config.section_order = order
      config.save

      assert File.file?(path)
      assert_equal order, AnnotateRails::Config.new(path).section_order
    end
  end

  def test_save_requires_a_complete_section_order
    Dir.mktmpdir do |dir|
      path = File.join(dir, ".annotate_rails.yml")
      config = AnnotateRails::Config.new(path)
      config.section_order = AnnotateRails::Sections::ORDER.first(5)

      error = assert_raises(AnnotateRails::ConfigError) { config.save }
      assert_match(/missing/, error.message)
    end
  end

  def test_console_hirb_defaults_off
    config = AnnotateRails::Config.new(File.join(Dir.mktmpdir, "missing.yml"))
    refute config.console_hirb?
  end

  def test_console_hirb_override
    Dir.mktmpdir do |dir|
      path = File.join(dir, ".annotate_rails.yml")
      File.write(path, "console:\n  hirb: true\n")

      assert AnnotateRails::Config.new(path).console_hirb?
    end
  end

  def test_rejects_non_boolean_console_hirb
    Dir.mktmpdir do |dir|
      path = File.join(dir, ".annotate_rails.yml")
      File.write(path, "console:\n  hirb: sometimes\n")

      error = assert_raises(AnnotateRails::ConfigError) { AnnotateRails::Config.new(path) }
      assert_match(/hirb/, error.message)
    end
  end
end
