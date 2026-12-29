# frozen_string_literal: true

require "action_dispatch/routing/inspector"

module AnnotateRails
  class RouteMapper
    Route = Struct.new(:name, :verb, :path, :controller, :action, keyword_init: true) do
      def helper
        return nil if name.nil? || name.empty?

        "#{name}_path"
      end
    end

    class << self
      def routes(route_set = nil)
        new(route_set).routes
      end
    end

    def initialize(route_set = nil)
      @route_set = route_set
    end

    def routes
      result = collect_routes.flat_map { |wrapper| build_routes(wrapper) }
      resolve_shared_helpers(result)
    rescue StandardError
      []
    end

    def routes_for(controller_path)
      routes.select { |route| route.controller == controller_path.to_s }
    end

    private

    def collect_routes
      set = @route_set || default_route_set
      return [] unless set

      set.routes.map { |route| ActionDispatch::Routing::RouteWrapper.new(route) }
        .reject(&:internal?)
        .reject(&:engine?)
    end

    def default_route_set
      return nil unless defined?(::Rails) && ::Rails.respond_to?(:application) && ::Rails.application

      ::Rails.application.routes
    end

    def build_routes(wrapper)
      controller = wrapper.controller.to_s
      action = wrapper.action.to_s
      return [] if controller.empty? || action.empty?
      return [] if controller.start_with?(":") || action.start_with?(":")

      verbs_for(wrapper.verb).map do |verb|
        Route.new(
          name: normalize_name(wrapper.name),
          verb: verb,
          path: normalize_path(wrapper.path),
          controller: controller,
          action: action
        )
      end
    end

    # Rails does not name the create/update/destroy routes separately. They
    # share the collection or member path helper with index/show. Fill the
    # missing names from a named route on the same controller and path.
    def resolve_shared_helpers(routes)
      named_by_path = routes.select(&:name).group_by { |route| [route.controller, route.path] }

      routes.each do |route|
        next if route.name

        candidates = named_by_path[[route.controller, route.path]]
        next unless candidates

        preferred = candidates.find { |candidate| candidate.verb == "GET" } || candidates.first
        route.name = preferred.name
      end

      routes
    end

    def normalize_name(name)
      value = name.to_s
      value.empty? ? nil : value
    end

    def normalize_path(path)
      path.to_s.sub(/\(\.:format\)\z/, "")
    end

    def verbs_for(verb)
      case verb
      when String
        verb.split("|").map { |value| value.strip.upcase }.reject(&:empty?)
      when Array
        verb.map { |value| value.to_s.upcase }
      else
        ["ANY"]
      end
    end
  end
end
