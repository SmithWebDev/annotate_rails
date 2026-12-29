# frozen_string_literal: true

require "test_helper"
require "action_dispatch"
require "action_dispatch/routing"

class RouteMapperTest < Minitest::Test
  def build_route_set
    routes = ActionDispatch::Routing::RouteSet.new
    routes.draw do
      get "/", to: "pages#index", as: :root
      resources :pages
      match "/multi", to: "pages#multi", via: %i[get post], as: :multi
    end
    routes
  end

  def test_maps_resources_to_routes
    mapper = AnnotateRails::RouteMapper.new(build_route_set)
    routes = mapper.routes_for("pages")

    assert routes.any? { |r| r.verb == "GET" && r.path == "/pages" && r.helper == "pages_path" }
    assert routes.any? { |r| r.verb == "POST" && r.path == "/pages" && r.helper == "pages_path" }
    assert routes.any? { |r| r.verb == "GET" && r.path == "/pages/:id" && r.helper == "page_path" }
    assert routes.any? { |r| r.verb == "DELETE" && r.path == "/pages/:id" && r.action == "destroy" && r.helper == "page_path" }
    assert routes.any? { |r| r.verb == "PATCH" && r.path == "/pages/:id" && r.helper == "page_path" }
    assert routes.any? { |r| r.verb == "PUT" && r.path == "/pages/:id" && r.helper == "page_path" }
    assert routes.any? { |r| r.verb == "POST" && r.path == "/pages" && r.helper == "pages_path" }
  end

  def test_trims_format_segment
    mapper = AnnotateRails::RouteMapper.new(build_route_set)
    routes = mapper.routes_for("pages")

    refute routes.any? { |r| r.path.include?("(.:format)") }
  end

  def test_maps_multiple_verbs
    mapper = AnnotateRails::RouteMapper.new(build_route_set)
    routes = mapper.routes_for("pages").select { |r| r.path == "/multi" }

    assert_equal %w[GET POST], routes.map(&:verb).sort
  end

  def test_returns_empty_without_route_set
    mapper = AnnotateRails::RouteMapper.new(nil)
    assert_equal [], mapper.routes
  end
end
