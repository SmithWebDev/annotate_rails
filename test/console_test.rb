# frozen_string_literal: true

require "test_helper"
require "stringio"

class ConsoleTest < Minitest::Test
  def setup
    AnnotateRails.reset_config!
  end

  def teardown
    AnnotateRails.reset_config!
    Object.send(:remove_const, :ZzPreviewModel) if defined?(ZzPreviewModel)
    Object.send(:remove_const, :ZzFakeBase) if defined?(ZzFakeBase)
  end

  def with_model(source: model_source)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "app/models/zz_preview_model.rb")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, source)
      load path
      yield dir, path
    end
  end

  def model_source
    <<~RUBY
      class ZzFakeBase
        def self.validates(*); end
        def self.belongs_to(*); end
      end

      class ZzPreviewModel < ZzFakeBase
        def self.columns
          [Struct.new(:name, :type, :null, :limit).new("name", :string, false, nil)]
        end

        def self.primary_key
          "id"
        end

        validates :name, presence: true
        belongs_to :account
      end
    RUBY
  end

  def test_preview_prints_without_writing
    with_model do |dir, path|
      original = File.read(path)
      out = StringIO.new

      result = AnnotateRails.preview(ZzPreviewModel, root: dir, out: out)
      output = out.string

      assert_equal :organized, result.status
      assert_includes output, "# annotate_rails preview for ZzPreviewModel"
      assert_includes output, "# Source: app/models/zz_preview_model.rb"
      assert_includes output, "# associations"
      assert_includes output, "belongs_to :account"
      assert_includes output, "# validations"
      assert_includes output, "validates :name, presence: true"
      assert_equal original, File.read(path)
      refute Dir.exist?(File.join(dir, ".annotate_rails"))
    end
  end

  def test_preview_with_custom_order_prints_yaml
    with_model do |dir, _path|
      out = StringIO.new
      custom = AnnotateRails::Sections::ORDER.reverse

      AnnotateRails.preview(ZzPreviewModel, section_order: custom, root: dir, out: out)
      output = out.string

      assert_includes output, "# To keep this order, add to .annotate_rails.yml:"
      assert_includes output, "organize:"
      assert_includes output, "  section_order:"
      assert output.index("# private instance methods") < output.index("# extends")
    end
  end

  def test_preview_insert_only_keeps_statement_order
    with_model do |dir, _path|
      out = StringIO.new

      AnnotateRails.preview(ZzPreviewModel, insert_only: true, root: dir, out: out)
      output = out.string

      assert output.index("validates :name") < output.index("belongs_to :account")
      refute_includes output, "# callbacks"
    end
  end

  def test_organize_proxy_saves_section_order
    Dir.mktmpdir do |dir|
      path = File.join(dir, ".annotate_rails.yml")
      order = AnnotateRails::Sections::ORDER.reverse

      AnnotateRails.organize(root: dir).section_order = order
      AnnotateRails.organize(root: dir).save

      assert File.file?(path)
      assert_equal order, AnnotateRails::Config.new(path).section_order
    end
  end

  def test_config_object_saves_section_order
    Dir.mktmpdir do |dir|
      path = File.join(dir, ".annotate_rails.yml")
      order = AnnotateRails::Sections::ORDER.reverse

      AnnotateRails.config(root: dir).section_order = order
      AnnotateRails.config(root: dir).save

      assert_equal order, AnnotateRails::Config.new(path).section_order
    end
  end

  def test_sections_and_section_order_readers
    assert_equal AnnotateRails::Sections::ORDER, AnnotateRails.sections

    Dir.mktmpdir do |dir|
      assert_equal AnnotateRails::Sections::ORDER, AnnotateRails.section_order(root: dir)
    end
  end

  def test_hirb_install_is_silent_when_disabled
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, ".annotate_rails.yml"), "console:\n  hirb: false\n")
      AnnotateRails.reset_config!
      out = StringIO.new

      AnnotateRails::Console.install!(root: dir, hirb: nil, out: out)

      assert_empty out.string
    end
  end

  def test_hirb_install_reminds_when_missing
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, ".annotate_rails.yml"), "console:\n  hirb: true\n")
      AnnotateRails.reset_config!
      out = StringIO.new

      AnnotateRails::Console.install!(root: dir, hirb: nil, out: out)

      assert_includes out.string, 'gem "hirb"'
    end
  end

  def test_hirb_install_enables_available_hirb
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, ".annotate_rails.yml"), "console:\n  hirb: true\n")
      AnnotateRails.reset_config!
      out = StringIO.new
      fake = Class.new do
        class << self
          attr_reader :enabled
        end

        def self.enable
          @enabled = true
        end
      end

      AnnotateRails::Console.install!(root: dir, hirb: fake, out: out)

      assert fake.enabled
      assert_empty out.string
    end
  end
end
