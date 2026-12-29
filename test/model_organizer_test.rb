# frozen_string_literal: true

require "test_helper"

class ModelOrganizerTest < Minitest::Test
  Metadata = Struct.new(:associations, :validations)

  def build(associations: [], validations: [], **options)
    AnnotateRails::ModelOrganizer.new(
      metadata: Metadata.new(associations, validations),
      model_name: options.delete(:model_name) || "User",
      **options
    )
  end

  def organize(source, **options)
    build(**options).organize(source)
  end

  def test_empty_model_gets_full_template
    result = organize(
      "class User < ApplicationRecord\nend\n",
      associations: ["belongs_to :account"],
      validations: ["validates :name, presence: true"]
    )

    assert_equal :organized, result.status
    source = result.source

    AnnotateRails::Sections::ORDER.each do |section|
      assert_includes source, "# #{AnnotateRails::Sections::LABELS.fetch(section)}"
    end

    assert_includes source, "belongs_to :account"
    assert_includes source, "validates :name, presence: true"
    assert_includes source, "class << self"
    assert source.index("# associations") < source.index("belongs_to :account")
    assert source.index("belongs_to :account") < source.index("# validations")
    assert source.index("# validations") < source.index("validates :name")
  end

  def test_reorders_existing_statements
    source = <<~RUBY
      class User < ApplicationRecord
        validates :name, presence: true
        belongs_to :account
        scope :active, -> { where(active: true) }
        private

        def secret
        end

        public

        def visible
        end
      end
    RUBY

    result = organize(source)
    organized = result.source

    assert_equal :organized, result.status
    assert organized.index("# associations") < organized.index("belongs_to :account")
    assert organized.index("belongs_to :account") < organized.index("# validations")
    assert organized.index("# validations") < organized.index("validates :name")
    assert organized.index("# scopes") < organized.index("scope :active")
    assert organized.index("private") < organized.index("def secret")
    assert organized.index("def visible") < organized.index("def secret")
  end

  def test_is_idempotent
    source = <<~RUBY
      class User < ApplicationRecord
        validates :name, presence: true
        belongs_to :account
      end
    RUBY

    first = organize(source)
    second = organize(first.source)

    assert_equal :organized, first.status
    assert_equal :unchanged, second.status
    assert_equal first.source, second.source
  end

  def test_preserves_comments_with_their_statements
    source = <<~RUBY
      class User < ApplicationRecord
        # The account this user belongs to
        belongs_to :account
        # Name is required
        validates :name, presence: true
      end
    RUBY

    organized = organize(source).source

    assert organized.index("# The account this user belongs to") < organized.index("belongs_to :account")
    assert organized.index("# Name is required") < organized.index("validates :name")
  end

  def test_guard_skips_class_method_reference
    source = <<~RUBY
      class User < ApplicationRecord
        def self.roles = %w[admin member]
        validates :role, inclusion: { in: roles }
      end
    RUBY

    result = organize(source)

    assert_equal :skipped, result.status
    assert result.warnings.any? { |warning| warning.include?("roles") }
    assert_equal source, result.source
  end

  def test_constants_are_moved_before_validations
    source = <<~RUBY
      class User < ApplicationRecord
        ROLES = %w[admin member]
        validates :role, inclusion: { in: ROLES }
      end
    RUBY

    result = organize(source)

    assert_equal :organized, result.status
    assert result.source.index("ROLES") < result.source.index("validates :role")
    assert result.warnings.empty?
  end

  def test_multiline_statements_are_preserved
    source = <<~RUBY
      class User < ApplicationRecord
        has_many :posts,
          -> { where(published: true) },
          dependent: :destroy
        validates :name, presence: true
      end
    RUBY

    organized = organize(source).source

    assert_includes organized, "has_many :posts,\n    -> { where(published: true) },\n    dependent: :destroy"
    assert organized.index("has_many :posts") < organized.index("validates :name")
  end

  def test_namespaced_model_indentation
    source = <<~RUBY
      module Admin
        class User < ApplicationRecord
          validates :name, presence: true
          belongs_to :account
        end
      end
    RUBY

    organized = organize(source, model_name: "Admin::User").source

    assert_includes organized, "    # associations"
    assert_includes organized, "    belongs_to :account"
    assert organized.index("    # associations") < organized.index("    # validations")
  end

  def test_custom_section_order
    source = <<~RUBY
      class User < ApplicationRecord
        belongs_to :account
        validates :name, presence: true
      end
    RUBY

    organized = organize(
      source,
      section_order: %i[validations associations] + (AnnotateRails::Sections::ORDER - %i[validations associations])
    ).source

    assert organized.index("# validations") < organized.index("# associations")
  end

  def test_unknown_macros_go_to_additional_config
    source = <<~RUBY
      class User < ApplicationRecord
        has_secure_password
        validates :name, presence: true
      end
    RUBY

    organized = organize(source).source

    assert organized.index("# additional config") < organized.index("has_secure_password")
    assert organized.index("has_secure_password") < organized.index("# class methods")
  end

  def test_sorbet_signature_stays_with_method
    source = <<~RUBY
      class User < ApplicationRecord
        sig { returns(String) }
        def name
          "x"
        end
      end
    RUBY

    organized = organize(source).source

    assert organized.index("sig { returns(String) }") < organized.index("def name")
    assert_includes organized, "sig { returns(String) }\n  def name"
  end

  def test_one_line_class
    organized = organize(
      "class User < ApplicationRecord; end\n",
      associations: ["belongs_to :account"]
    ).source

    assert_includes organized, "class User < ApplicationRecord\n"
    assert_includes organized, "# associations"
    assert_includes organized, "belongs_to :account"
    assert_includes organized, "end\n"
  end

  def test_insert_only_preserves_statement_order
    source = <<~RUBY
      class User < ApplicationRecord
        validates :name, presence: true
        belongs_to :account
        scope :active, -> { where(active: true) }
      end
    RUBY

    result = organize(source, reorder_existing: false)
    organized = result.source

    assert_equal :organized, result.status
    assert organized.index("validates :name") < organized.index("belongs_to :account")
    assert organized.index("belongs_to :account") < organized.index("scope :active")
    assert organized.index("# validations") < organized.index("validates :name")
    assert organized.index("# associations") < organized.index("belongs_to :account")
    assert organized.index("# scopes") < organized.index("scope :active")
    refute_includes organized, "# callbacks"
    refute_includes organized, "# constants"
  end

  def test_insert_only_is_idempotent
    source = <<~RUBY
      class User < ApplicationRecord
        validates :name, presence: true
        belongs_to :account
      end
    RUBY

    first = organize(source, reorder_existing: false)
    second = organize(first.source, reorder_existing: false)

    assert_equal :organized, first.status
    assert_equal :unchanged, second.status
    assert_equal first.source, second.source
  end

  def test_insert_only_adds_generated_sections_before_later_code
    source = <<~RUBY
      class User < ApplicationRecord
        scope :active, -> { where(active: true) }
      end
    RUBY

    organized = organize(
      source,
      reorder_existing: false,
      associations: ["belongs_to :account"],
      validations: ["validates :name, presence: true"]
    ).source

    assert organized.index("# associations") < organized.index("belongs_to :account")
    assert organized.index("belongs_to :account") < organized.index("# validations")
    assert organized.index("# validations") < organized.index("validates :name")
    assert organized.index("validates :name") < organized.index("# scopes")
    assert organized.index("# scopes") < organized.index("scope :active")
  end

  def test_insert_only_keeps_visibility_keyword_in_place
    source = <<~RUBY
      class User < ApplicationRecord
        def visible
        end

        private

        def secret
        end
      end
    RUBY

    organized = organize(source, reorder_existing: false).source

    assert organized.index("# public instance methods") < organized.index("def visible")
    assert organized.index("# private instance methods") < organized.index("private")
    assert organized.index("private") < organized.index("def secret")
  end

  def test_insert_only_dedupes_generated_lines
    source = <<~RUBY
      class User < ApplicationRecord
        belongs_to :account
        validates :name, presence: true
      end
    RUBY

    organized = organize(
      source,
      reorder_existing: false,
      associations: ["belongs_to :account"],
      validations: ["validates :name, presence: true"]
    ).source

    assert_equal 1, organized.scan("belongs_to :account").length
    assert_equal 1, organized.scan("validates :name, presence: true").length
  end

  def test_insert_only_on_empty_model_uses_full_template
    result = organize(
      "class User < ApplicationRecord\nend\n",
      reorder_existing: false,
      associations: ["belongs_to :account"]
    )

    assert_equal :organized, result.status
    AnnotateRails::Sections::ORDER.each do |section|
      assert_includes result.source, "# #{AnnotateRails::Sections::LABELS.fetch(section)}"
    end
    assert_includes result.source, "belongs_to :account"
  end
end
