# frozen_string_literal: true

require "rails/generators"
require "annotate_rails"

module AnnotateRails
  module Generators
    class HookGenerator < Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)

      def copy_hook_file
        copy_file "annotate_rails.rake", "lib/tasks/annotate_rails.rake"
      end
    end
  end
end
