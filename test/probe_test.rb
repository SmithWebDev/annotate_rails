# frozen_string_literal: true

require "test_helper"
require "active_record"
require "stringio"

class ProbeTest < Minitest::Test
  def setup
    ActiveRecord::Base.logger = nil
    ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
    ActiveRecord::Schema.define do
      create_table :probe_users, force: true do |table|
        table.string :name, null: false
        table.references :account
        table.timestamps
        table.index :name
      end
    end

    Object.send(:remove_const, :ProbeUser) if defined?(ProbeUser)
    Object.const_set(:ProbeUser, Class.new(ActiveRecord::Base) do
      self.table_name = "probe_users"
      belongs_to :account, optional: true
      validates :name, presence: true
    end)
  end

  def teardown
    Object.send(:remove_const, :ProbeUser) if defined?(ProbeUser)
  end

  def test_probe_prints_schema_summary
    out = StringIO.new
    result = AnnotateRails.probe(ProbeUser, out: out)
    text = out.string

    assert_includes text, "# annotate_rails probe for ProbeUser"
    assert_includes text, "# Table: probe_users"
    assert_includes text, "# Primary key: id"
    assert_includes text, "# Columns:"
    assert_includes text, "name"
    assert_includes text, "not null"
    assert_includes text, "# Associations:"
    assert_includes text, "belongs_to :account"
    assert_includes text, "# Validations:"
    assert_includes text, "validates :name, presence: true"
    assert_includes text, "# Indexes:"
    assert_includes text, "index_probe_users_on_name"
    assert_equal text.chomp, result
  end

  def test_generate_fixture_excludes_primary_key_and_timestamps
    fixture = AnnotateRails.generate_fixture(ProbeUser)

    assert_includes fixture, "probe_user_fixture:"
    assert_includes fixture, "  name: string"
    assert_includes fixture, "  account_id: integer"
    refute_match(/^\s+id:/, fixture)
    refute_includes fixture, "created_at"
    refute_includes fixture, "updated_at"
  end

  def test_fixture_writes_to_the_supplied_output
    out = StringIO.new

    result = AnnotateRails.fixture(ProbeUser, out: out)

    assert_nil result
    assert_includes out.string, "probe_user_fixture:"
  end

  def test_model_level_aliases_are_installed
    AnnotateRails::Console.install!(hirb: nil, out: StringIO.new, root: Dir.pwd)

    assert ProbeUser.respond_to?(:probe)
    assert ProbeUser.respond_to?(:fixture)
    assert ProbeUser.respond_to?(:preview)
    refute ProbeUser.respond_to?(:print_fixture)

    probe_out = StringIO.new
    result = ProbeUser.probe(out: probe_out)
    assert_includes probe_out.string, "# annotate_rails probe for ProbeUser"
    assert_equal probe_out.string.chomp, result

    fixture_out = StringIO.new
    assert_nil ProbeUser.fixture(out: fixture_out)
    assert_includes fixture_out.string, "probe_user_fixture:"
  end

  def test_model_preview_alias
    AnnotateRails::Console.install!(hirb: nil, out: StringIO.new, root: Dir.pwd)

    Dir.mktmpdir do |dir|
      path = File.join(dir, "app/models/zz_alias_preview_model.rb")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, <<~RUBY)
        class ZzAliasPreviewModel < ActiveRecord::Base
          self.table_name = "probe_users"
        end
      RUBY
      load path

      out = StringIO.new
      result = ZzAliasPreviewModel.preview(out: out)

      assert_instance_of AnnotateRails::ModelOrganizer::Result, result
      assert_includes out.string, "# annotate_rails preview for ZzAliasPreviewModel"
    ensure
      Object.send(:remove_const, :ZzAliasPreviewModel) if defined?(ZzAliasPreviewModel)
    end
  end
end
