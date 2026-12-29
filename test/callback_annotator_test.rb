# frozen_string_literal: true

require "test_helper"

class CallbackAnnotatorTest < Minitest::Test
  Entry = AnnotateRails::CallbackInspector::CallbackEntry

  def entry(type: "before_save", name: "normalize", options: nil, source: nil)
    Entry.new(type: type, method_name: name, options: options, source: source)
  end

  def with_file(source)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "app/models/user.rb")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, source)
      yield path
    end
  end

  def test_places_callbacks_after_schema_block
    source = <<~RUBY
      # == Schema Information
      #
      # Table name: users
      #
      # frozen_string_literal: true

      class User < ApplicationRecord
        before_save :normalize
      end
    RUBY

    with_file(source) do |path|
      annotator = AnnotateRails::CallbackAnnotator.new
      result = annotator.annotate(Object, path, callbacks: [entry])

      assert_equal :annotated, result.status
      content = File.read(path)
      schema = content.index("# == Schema Information")
      callbacks = content.index("# == Callbacks ==")
      klass = content.index("class User")

      assert schema < callbacks
      assert callbacks < klass
      assert_includes content, "before_save  :normalize"
    end
  end

  def test_is_idempotent
    source = <<~RUBY
      class User < ApplicationRecord
        before_save :normalize
      end
    RUBY

    with_file(source) do |path|
      annotator = AnnotateRails::CallbackAnnotator.new
      annotator.annotate(Object, path, callbacks: [entry])
      first = File.read(path)
      second = annotator.annotate(Object, path, callbacks: [entry])

      assert_equal :unchanged, second.status
      assert_equal first, File.read(path)
    end
  end

  def test_removes_stale_block_when_no_callbacks
    source = <<~RUBY
      class User < ApplicationRecord
      end
    RUBY

    with_file(source) do |path|
      annotator = AnnotateRails::CallbackAnnotator.new
      annotator.annotate(Object, path, callbacks: [entry])
      assert_includes File.read(path), "# == Callbacks =="

      result = annotator.annotate(Object, path, callbacks: [])
      assert_equal :removed, result.status
      refute_includes File.read(path), "# == Callbacks =="
    end
  end

  def test_remove_explicit
    source = <<~RUBY
      class User < ApplicationRecord
      end
    RUBY

    with_file(source) do |path|
      annotator = AnnotateRails::CallbackAnnotator.new
      annotator.annotate(Object, path, callbacks: [entry])

      result = annotator.remove(path)
      assert_equal :removed, result.status
      refute_includes File.read(path), "# == Callbacks =="
    end
  end

  def test_keeps_magic_comment_first
    source = <<~RUBY
      # frozen_string_literal: true

      class User < ApplicationRecord
      end
    RUBY

    with_file(source) do |path|
      AnnotateRails::CallbackAnnotator.new.annotate(Object, path, callbacks: [entry])
      content = File.read(path)

      assert content.index("frozen_string_literal") < content.index("# == Callbacks ==")
    end
  end
end
