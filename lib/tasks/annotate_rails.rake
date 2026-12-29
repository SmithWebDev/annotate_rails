# frozen_string_literal: true

namespace :annotate_rails do
  runner = lambda do
    AnnotateRails::Runner.new(dry_run: %w[1 true].include?(ENV["DRY_RUN"]))
  end

  desc "Run all enabled annotate_rails modules"
  task all: :environment do
    runner.call.run_all
  end

  desc "Preview model organization without writing"
  task :preview, [:model] => :environment do |_task, args|
    order = ENV["SECTION_ORDER"]&.split(",")&.map(&:strip)&.reject(&:empty?)&.map(&:to_sym)

    if args[:model].to_s.empty?
      AnnotateRails.preview_all(section_order: order)
    else
      AnnotateRails.preview(args[:model].constantize, section_order: order)
    end
  end

  %i[models routes controllers callbacks view_components organize].each do |name|
    desc "Run the annotate_rails #{name} module"
    task name => :environment do
      runner.call.run(name)
    end
  end

  desc "Exit non-zero when organize, controller, or callback annotations are stale"
  task check: :environment do
    results = AnnotateRails::Runner.new(dry_run: true).run_all
    changed = results.any? { |result| %i[would_change organized].include?(result.status) }
    abort "annotate_rails:check failed; run rails annotate_rails:all" if changed
  end

  namespace :backups do
    desc "List annotate_rails backups"
    task :list do
      AnnotateRails::Runner.new.backup.list.each { |path| puts path }
    end
  end

  desc "Restore the newest backup for a path: annotate_rails:restore[app/models/user.rb]"
  task :restore, [:path] do |_task, args|
    path = args[:path] or abort "usage: rails annotate_rails:restore[app/models/user.rb]"
    restored = AnnotateRails::Runner.new.backup.restore(path)
    puts(restored ? "restored #{path}" : "no backup for #{path}")
  end
end
