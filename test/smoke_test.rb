# frozen_string_literal: true

require "test_helper"

class SmokeTest < Minitest::Test
  def test_version_is_present
    refute_nil AnnotateRails::VERSION
    refute_empty AnnotateRails::VERSION
  end
end
