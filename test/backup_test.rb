# frozen_string_literal: true

require "test_helper"

class BackupTest < Minitest::Test
  def test_saves_lists_and_restores
    Dir.mktmpdir do |dir|
      path = File.join(dir, "app/models/user.rb")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, "old\n")

      backup = AnnotateRails::Backup.new(root: dir, dir: ".annotate_rails/backups", limit: 10)
      backup.save(path, "old\n")
      sleep 0.01
      backup.save(path, "newer\n")

      assert_equal 2, backup.list("app/models/user.rb").length
      restored = backup.restore(path)

      refute_nil restored
      assert_equal "newer\n", File.read(path)
    end
  end

  def test_prunes_to_limit
    Dir.mktmpdir do |dir|
      path = File.join(dir, "app/models/user.rb")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, "current\n")

      backup = AnnotateRails::Backup.new(root: dir, dir: ".annotate_rails/backups", limit: 2)
      3.times do |index|
        backup.save(path, "version #{index}\n")
        sleep 0.01
      end

      assert_equal 2, backup.list("app/models/user.rb").length
    end
  end

  def test_restores_specific_timestamp
    Dir.mktmpdir do |dir|
      path = File.join(dir, "app/models/user.rb")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, "current\n")

      backup = AnnotateRails::Backup.new(root: dir, dir: ".annotate_rails/backups", limit: 10)
      first = backup.save(path, "first\n")
      sleep 0.01
      backup.save(path, "second\n")

      timestamp = File.basename(File.dirname(first))
      backup.restore(path, timestamp: timestamp)

      assert_equal "first\n", File.read(path)
    end
  end
end
