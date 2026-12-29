# frozen_string_literal: true

require "annotaterb"
require "prism"

require_relative "annotate_rails/version"
require_relative "annotate_rails/sections"
require_relative "annotate_rails/config"
require_relative "annotate_rails/route_mapper"
require_relative "annotate_rails/source_file"
require_relative "annotate_rails/controller_annotator"
require_relative "annotate_rails/model_metadata"
require_relative "annotate_rails/model_organizer"
require_relative "annotate_rails/callback_inspector"
require_relative "annotate_rails/callback_annotator"
require_relative "annotate_rails/backup"
require_relative "annotate_rails/model_discovery"
require_relative "annotate_rails/modules"
require_relative "annotate_rails/runner"
require_relative "annotate_rails/core"
require_relative "annotate_rails/generator_hooks"
require_relative "annotate_rails/railtie" if defined?(Rails::Railtie)
