# frozen_string_literal: true

require "test_helper"

class ModelMetadataTest < Minitest::Test
  Column = AnnotateRails::ModelMetadata::Column

  def build(columns, primary_key: "id")
    AnnotateRails::ModelMetadata.from_columns(columns, primary_key: primary_key)
  end

  def test_associations_from_foreign_keys
    metadata = build([
      Column.new(name: "id", type: :integer, null: false),
      Column.new(name: "account_id", type: :integer, null: false),
      Column.new(name: "owner_id", type: :integer, null: true),
      Column.new(name: "name", type: :string, null: false)
    ])

    assert_equal ["belongs_to :account", "belongs_to :owner"], metadata.associations
  end

  def test_validations_from_required_and_limited_columns
    metadata = build([
      Column.new(name: "id", type: :integer, null: false),
      Column.new(name: "account_id", type: :integer, null: false),
      Column.new(name: "name", type: :string, null: false, limit: 40),
      Column.new(name: "code", type: :string, null: false, limit: 10),
      Column.new(name: "notes", type: :text, null: true, limit: 1000),
      Column.new(name: "created_at", type: :datetime, null: false),
      Column.new(name: "updated_at", type: :datetime, null: false)
    ])

    assert_equal [
      "validates :code, presence: true",
      "validates :code, length: {maximum: 10}",
      "validates :name, presence: true",
      "validates :name, length: {maximum: 40}",
      "validates :notes, length: {maximum: 1000}"
    ], metadata.validations
  end

  def test_missing_table_returns_empty_metadata
    model = Object.new
    def model.columns = raise(StandardError, "no table")
    def model.primary_key = "id"

    metadata = AnnotateRails::ModelMetadata.for(model)

    assert_equal [], metadata.associations
    assert_equal [], metadata.validations
  end
end
