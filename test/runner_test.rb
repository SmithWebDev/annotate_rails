# frozen_string_literal: true

require "test_helper"

class RunnerTest < Minitest::Test
  Metadata = AnnotateRails::ModelMetadata

  FakeModel = Struct.new(:name, :primary_key) do
    def columns = []
    def abstract_class? = false
  end

  def with_project(source)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "app/models/user.rb")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, source)
      yield dir, path
    end
  end

  def build_runner(dir, **options)
    config = AnnotateRails::Config.new(File.join(dir, ".annotate_rails.yml"))
    AnnotateRails::Runner.new(config: config, root: dir, out: nil, **options)
  end

  def test_organize_file_writes_and_backs_up
    source = <<~RUBY
      class User < ApplicationRecord
        validates :name, presence: true
        belongs_to :account
      end
    RUBY

    with_project(source) do |dir, path|
      runner = build_runner(dir)
      metadata = Metadata.from_columns([
        Metadata::Column.new(name: "account_id", type: :integer, null: false),
        Metadata::Column.new(name: "name", type: :string, null: false)
      ], primary_key: "id")

      result = runner.organize_file(path, metadata: metadata)

      assert_equal :organized, result.status
      assert_includes File.read(path), "# associations"
      assert_includes File.read(path), "belongs_to :account"
      assert runner.backup.list("app/models/user.rb").any?
    end
  end

  def test_organize_module_is_idempotent
    source = <<~RUBY
      class User < ApplicationRecord
        validates :name, presence: true
        belongs_to :account
      end
    RUBY

    with_project(source) do |dir, path|
      runner = build_runner(dir)
      model = FakeModel.new("User", "id")

      runner.instance_variable_set(:@models, [[model, path]])
      first = runner.run(:organize)
      runner.instance_variable_set(:@models, [[model, path]])
      second = runner.run(:organize)

      assert_equal :organized, first.status
      assert_equal :unchanged, second.status
    end
  end

  def test_dry_run_does_not_write
    source = <<~RUBY
      class User < ApplicationRecord
        validates :name, presence: true
        belongs_to :account
      end
    RUBY

    with_project(source) do |dir, path|
      runner = build_runner(dir, dry_run: true)
      model = FakeModel.new("User", "id")
      runner.instance_variable_set(:@models, [[model, path]])
      result = runner.run(:organize)

      assert_equal :would_change, result.status
      assert_equal source, File.read(path)
      assert_empty runner.backup.list
    end
  end

  def test_disabled_modules_are_skipped
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, ".annotate_rails.yml"), <<~YAML)
        modules:
          models: false
          routes: false
          controllers: false
          callbacks: false
          view_components: false
          organize: false
      YAML

      runner = build_runner(dir)

      assert_equal [], runner.run_all
    end
  end

  def test_view_components_module_annotates_a_component
    require "view_component"

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, ".annotate_rails.yml"), <<~YAML)
        modules:
          models: false
          routes: false
          controllers: false
          callbacks: false
          view_components: true
          organize: false
        view_components:
          call_sites: false
      YAML

      component_path = File.join(dir, "app/components/zz_module_button_component.rb")
      FileUtils.mkdir_p(File.dirname(component_path))
      File.write(component_path, <<~RUBY)
        class ZzModuleButtonComponent < ViewComponent::Base
          def initialize(label:)
            @label = label
          end

          def call
          end
        end
      RUBY
      load component_path

      runner = build_runner(dir)
      first = runner.run(:view_components)
      second = runner.run(:view_components)

      assert_equal :annotated, first.status
      assert_includes File.read(component_path), "# == Component Information"
      assert_includes File.read(component_path), "label:"
      assert_equal :unchanged, second.status
    ensure
      Object.send(:remove_const, :ZzModuleButtonComponent) if defined?(ZzModuleButtonComponent)
    end
  end
end
