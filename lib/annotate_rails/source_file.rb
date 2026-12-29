# frozen_string_literal: true

require "fileutils"
require "tempfile"

module AnnotateRails
  module SourceFile
    module_function

    def write_atomic(path, content)
      directory = File.dirname(path)
      mode = File.stat(path).mode

      Tempfile.create(["annotate_rails", ".rb"], directory) do |tempfile|
        tempfile.binmode
        tempfile.write(content)
        tempfile.flush
        File.chmod(mode, tempfile.path)
        FileUtils.mv(tempfile.path, path)
      end
    end
  end
end
