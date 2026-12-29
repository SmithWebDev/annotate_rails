# frozen_string_literal: true

require "fileutils"
require "pathname"
require_relative "source_file"

module AnnotateRails
  class Backup
    attr_reader :root, :dir, :limit

    def initialize(root:, dir:, limit:)
      @root = File.expand_path(root)
      @dir = File.expand_path(dir, @root)
      @limit = limit
    end

    def save(path, content, name: nil)
      relative = name || relative_path(path)
      timestamp = Time.now.utc.strftime("%Y%m%dT%H%M%S%6NZ")
      destination = File.join(dir, timestamp, relative)

      FileUtils.mkdir_p(File.dirname(destination))
      File.write(destination, content)
      prune(relative)
      destination
    end

    def list(relative = nil)
      pattern = relative ? File.join(dir, "*", relative) : File.join(dir, "*", "**", "*")
      Dir.glob(pattern).select { |path| File.file?(path) }.sort
    end

    def restore(path, timestamp: nil)
      relative = relative_path(path)
      candidates = list(relative)
      return nil if candidates.empty?

      chosen = timestamp ? candidates.find { |candidate| candidate.include?("/#{timestamp}/") } : candidates.last
      return nil unless chosen

      SourceFile.write_atomic(File.expand_path(path), File.read(chosen))
      chosen
    end

    def relative_path(path)
      Pathname.new(File.expand_path(path)).relative_path_from(Pathname.new(root)).to_s
    end

    private

    def prune(relative)
      entries = list(relative)
      entries[0...-limit].each do |entry|
        File.delete(entry)
        parent = File.dirname(entry)
        Dir.rmdir(parent) if Dir.exist?(parent) && Dir.empty?(parent)
      end
    end
  end
end
