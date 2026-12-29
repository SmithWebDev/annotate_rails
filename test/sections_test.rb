# frozen_string_literal: true

require "test_helper"

class SectionsTest < Minitest::Test
  def test_recognizes_dotted_headers
    assert_equal :associations, AnnotateRails::Sections.key_for_header("  # associations ............\n")
    assert_equal :additional_config, AnnotateRails::Sections.key_for_header(
      "  # additional config (accepts_nested_attribute_for, etc.) ....\n"
    )
    assert_equal :private_instance_methods, AnnotateRails::Sections.key_for_header(
      "  # private instance methods .................................\n"
    )
  end

  def test_ignores_normal_comments
    assert_nil AnnotateRails::Sections.key_for_header("  # a normal comment\n")
  end
end
