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
end
