# frozen_string_literal: true

require "test_helper"

class ViewComponentCallSitesTest < Minitest::Test
  def with_app(views)
    Dir.mktmpdir do |dir|
      views.each do |relative, content|
        path = File.join(dir, relative)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, content)
      end
      yield dir
    end
  end

  def test_finds_static_component_renders
    with_app(
      "app/views/pages/home.html.erb" => <<~ERB
        <%= render ZzCallSiteButtonComponent.new(label: "Go") %>
        <%= render @dynamic %>
        <%= render partial: "shared/thing" %>
      ERB
    ) do |dir|
      result = AnnotateRails::ViewComponentCallSites.new(
        root: dir,
        known_components: ["ZzCallSiteButtonComponent"]
      ).scan

      assert result.available
      assert_equal 1, result.sites["ZzCallSiteButtonComponent"].length
      site = result.sites["ZzCallSiteButtonComponent"].first
      assert_equal "app/views/pages/home.html.erb", site.file
      assert_equal 1, site.line
    end
  end

  def test_finds_with_collection_and_parentheses
    with_app(
      "app/components/card_component.html.erb" => <<~ERB
        <%= render(ZzCallSiteButtonComponent.with_collection(@items)) %>
      ERB
    ) do |dir|
      result = AnnotateRails::ViewComponentCallSites.new(
        root: dir,
        known_components: ["ZzCallSiteButtonComponent"]
      ).scan

      assert_equal 1, result.sites["ZzCallSiteButtonComponent"].length
    end
  end

  def test_bypasses_when_herb_is_unavailable
    with_app("app/views/pages/home.html.erb" => "<%= render ZzCallSiteButtonComponent.new %>\n") do |dir|
      result = AnnotateRails::ViewComponentCallSites.new(
        root: dir,
        known_components: ["ZzCallSiteButtonComponent"],
        herb: nil
      ).scan

      refute result.available
      assert_includes result.message, "gem \"herb\""
      assert_empty result.sites
    end
  end
end
