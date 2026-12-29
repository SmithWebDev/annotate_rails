# frozen_string_literal: true

module AnnotateRails
  module Core
    module_function

    def load_rake_tasks
      return if @loaded

      Dir[File.expand_path("../tasks/*.rake", __dir__)].sort.each { |task| load task }
      @loaded = true
    end
  end
end
