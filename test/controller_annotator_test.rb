# frozen_string_literal: true

require "test_helper"

class ControllerAnnotatorTest < Minitest::Test
  Route = AnnotateRails::RouteMapper::Route

  def route(verb:, path:, action:, name: nil, controller: "pages")
    Route.new(name: name, verb: verb, path: path, controller: controller, action: action)
  end

  def pages_routes
    [
      route(verb: "GET", path: "/", action: "index", name: "root"),
      route(verb: "GET", path: "/pages", action: "index", name: "pages"),
      route(verb: "POST", path: "/pages", action: "create", name: "pages"),
      route(verb: "GET", path: "/pages/:id", action: "show", name: "page"),
      route(verb: "PATCH", path: "/pages/:id", action: "update", name: "page"),
      route(verb: "PUT", path: "/pages/:id", action: "update", name: "page"),
      route(verb: "DELETE", path: "/pages/:id", action: "destroy", name: "page")
    ]
  end

  def controller_source
    <<~RUBY
      # frozen_string_literal: true

      class PagesController < ApplicationController
        before_action :authenticate_user!
        before_action :set_page, only: %i[show edit update destroy]

        # Keep this comment
        def index
        end

        def create
        end

        def show
        end

        private

        def set_page
        end
      end
    RUBY
  end

  def with_controller(source = controller_source, path: "app/controllers/pages_controller.rb")
    Dir.mktmpdir do |dir|
      full_path = File.join(dir, path)
      FileUtils.mkdir_p(File.dirname(full_path))
      File.write(full_path, source)

      annotator = AnnotateRails::ControllerAnnotator.new(routes: pages_routes, mode: @mode, root: dir)
      result = annotator.annotate_file(full_path, controller_path: @controller_path)
      yield full_path, result, annotator
    end
  end

  def setup
    @mode = "inline"
    @controller_path = "pages"
  end

  def test_inline_mode_adds_route_comments_only
    with_controller do |path, result|
      assert_equal :annotated, result.status
      content = File.read(path)

      assert_includes content, "# GET / (root_path)"
      assert_includes content, "# GET /pages (pages_path)"
      assert_includes content, "# POST /pages (pages_path)"
      assert_includes content, "# Keep this comment"
      refute_includes content, "# == Controller Information"
      refute_match(/# GET.*\n\s*def set_page/, content)
    end
  end

  def test_summary_mode_adds_summary_only
    @mode = "summary"

    with_controller do |path, result|
      assert_equal :annotated, result.status
      content = File.read(path)

      assert_includes content, "# == Controller Information"
      assert_includes content, "# Controller: PagesController"
      assert_includes content, "# Parent:     ApplicationController"
      assert_includes content, "before_action :authenticate_user!"
      assert_includes content, "# Routes:"
      assert_includes content, "index"
      assert_includes content, "pages_path"
      refute_includes content, "# GET / (root_path)"

      frozen_index = content.index("frozen_string_literal")
      summary_index = content.index("# == Controller Information")
      class_index = content.index("class PagesController")
      assert frozen_index < summary_index
      assert summary_index < class_index
    end
  end

  def test_both_mode_adds_summary_and_inline
    @mode = "both"

    with_controller do |path|
      content = File.read(path)

      assert_includes content, "# == Controller Information"
      assert_includes content, "# GET / (root_path)"
    end
  end

  def test_is_idempotent
    with_controller do |path, _result, annotator|
      first = File.read(path)
      second = annotator.annotate_file(path, controller_path: "pages")

      assert_equal :unchanged, second.status
      assert_equal first, File.read(path)
    end
  end

  def test_switching_from_both_to_inline_removes_summary
    @mode = "both"

    with_controller do |path|
      assert_includes File.read(path), "# == Controller Information"

      inline = AnnotateRails::ControllerAnnotator.new(routes: pages_routes, mode: "inline", root: File.dirname(path))
      inline.annotate_file(path, controller_path: "pages")
      content = File.read(path)

      refute_includes content, "# == Controller Information"
      assert_includes content, "# GET / (root_path)"
    end
  end

  def test_switching_from_inline_to_summary_removes_inline_comments
    with_controller do |path|
      assert_includes File.read(path), "# GET / (root_path)"

      summary = AnnotateRails::ControllerAnnotator.new(routes: pages_routes, mode: "summary", root: File.dirname(path))
      summary.annotate_file(path, controller_path: "pages")
      content = File.read(path)

      assert_includes content, "# == Controller Information"
      refute_includes content, "# GET / (root_path)"
    end
  end

  def test_removes_stale_route_comments
    with_controller do |path|
      assert_includes File.read(path), "# GET / (root_path)"

      empty = AnnotateRails::ControllerAnnotator.new(routes: [], mode: "inline", root: File.dirname(path))
      empty.annotate_file(path, controller_path: "pages")

      refute_includes File.read(path), "# GET / (root_path)"
    end
  end

  def test_summary_without_routes_says_none
    @mode = "summary"

    Dir.mktmpdir do |dir|
      path = File.join(dir, "app/controllers/pages_controller.rb")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, controller_source)

      annotator = AnnotateRails::ControllerAnnotator.new(routes: [], mode: "summary", root: dir)
      annotator.annotate_file(path, controller_path: "pages")

      assert_includes File.read(path), "#   (none)"
    end
  end

  def test_namespaced_controller
    @controller_path = "admin/users"
    source = <<~RUBY
      module Admin
        class UsersController < ApplicationController
          def index
          end
        end
      end
    RUBY

    routes = [route(verb: "GET", path: "/admin/users", action: "index", name: "admin_users", controller: "admin/users")]

    Dir.mktmpdir do |dir|
      path = File.join(dir, "app/controllers/admin/users_controller.rb")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, source)

      annotator = AnnotateRails::ControllerAnnotator.new(routes: routes, mode: "inline", root: dir)
      annotator.annotate_file(path)

      content = File.read(path)
      assert_includes content, "# GET /admin/users (admin_users_path)"
      assert_includes content, "class UsersController"
    end
  end

  def test_replaces_scaffold_route_comments
    source = <<~RUBY
      class NotesController < ApplicationController
        # GET /notes or /notes.json
        def index
        end
      end
    RUBY

    Dir.mktmpdir do |dir|
      path = File.join(dir, "app/controllers/notes_controller.rb")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, source)

      routes = [route(verb: "GET", path: "/notes", action: "index", name: "notes", controller: "notes")]
      annotator = AnnotateRails::ControllerAnnotator.new(routes: routes, mode: "inline", root: dir)
      annotator.annotate_file(path, controller_path: "notes")

      content = File.read(path)
      refute_includes content, "# GET /notes or /notes.json"
      assert_includes content, "# GET /notes (notes_path)"
    end
  end

  def test_rejects_unknown_mode
    assert_raises(ArgumentError) do
      AnnotateRails::ControllerAnnotator.new(routes: [], mode: "loud")
    end
  end
end
