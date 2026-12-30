# frozen_string_literal: true

module AnnotateRails
  class ModelMetadata
    Column = Struct.new(:name, :type, :null, :limit, :default, keyword_init: true)

    class << self
      def for(model)
        new(columns: model.columns, primary_key: model.primary_key)
      rescue StandardError
        new(columns: [], primary_key: nil)
      end

      def from_columns(columns, primary_key: nil)
        new(columns: columns, primary_key: primary_key)
      end
    end

    attr_reader :columns, :primary_key

    def initialize(columns:, primary_key:)
      @columns = Array(columns).map { |column| normalize_column(column) }
      @primary_key = primary_key&.to_s
    end

    def associations
      foreign_key_columns.map { |column| "belongs_to :#{column.name.sub(/_id\z/, "")}" }
    end

    def validations
      required = required_columns
      limited = limit_columns
      (required + limited).uniq.sort_by(&:name).flat_map do |column|
        lines = []
        lines << "validates :#{column.name}, presence: true" if required.include?(column)
        lines << "validates :#{column.name}, length: {maximum: #{column.limit}}" if limited.include?(column)
        lines
      end
    end

    def primary_key_columns
      columns.select { |column| primary_key_column?(column) }.sort_by(&:name)
    end

    def foreign_key_columns
      columns.select { |column| foreign_key_column?(column) }.sort_by(&:name)
    end

    def required_columns
      columns.select { |column| required_column?(column) }.sort_by(&:name)
    end

    def limit_columns
      columns.select { |column| limit_column?(column) }.sort_by(&:name)
    end

    def fixture_columns
      columns.reject do |column|
        primary_key_column?(column) || timestamp_column?(column)
      end.sort_by(&:name)
    end

    private

    def normalize_column(column)
      Column.new(
        name: column.name.to_s,
        type: column.type.to_sym,
        null: column.null,
        limit: column.limit,
        default: column.default
      )
    end

    def primary_key_column?(column)
      column.name == primary_key
    end

    def foreign_key_column?(column)
      return false if primary_key_column?(column)

      column.name.end_with?("_id")
    end

    def timestamp_column?(column)
      column.type == :datetime && column.name.match?(/(created|updated|modified)/)
    end

    def required_column?(column)
      return false if primary_key_column?(column)
      return false if foreign_key_column?(column)
      return false if timestamp_column?(column)

      column.null == false
    end

    def limit_column?(column)
      return false if primary_key_column?(column)
      return false if foreign_key_column?(column)
      return false if timestamp_column?(column)

      %i[text string].include?(column.type) && column.limit.to_i.positive?
    end
  end
end
