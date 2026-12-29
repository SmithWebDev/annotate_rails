# frozen_string_literal: true

migration_tasks = %w[
  db:migrate db:migrate:up db:migrate:down db:migrate:reset db:migrate:redo db:rollback
]
migration_tasks += migration_tasks.map { |task| "#{task}:with_data" }

if defined?(Rails::Application) && Rails.version.split(".").first.to_i >= 6
  require "active_record"

  databases = ActiveRecord::Tasks::DatabaseTasks.setup_initial_database_yaml
  ActiveRecord::Tasks::DatabaseTasks.for_each(databases) do |database_name|
    migration_tasks.concat(
      %w[db:migrate db:migrate:up db:migrate:down db:rollback].map { |task| "#{task}:#{database_name}" }
    )
  end
end

migration_tasks.each do |task|
  next unless Rake::Task.task_defined?(task)
  next if ENV["ANNOTATE_RAILS_SKIP_ON_DB_TASKS"]

  Rake::Task[task].enhance do |current_task|
    task_name = Rake.application.top_level_tasks.last || current_task.name
    Rake::Task[task_name].enhance do
      AnnotateRails::Runner.new.run_after_migration
    end
  end
end
