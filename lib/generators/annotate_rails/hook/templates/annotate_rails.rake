# This rake task was added by the annotate_rails gem.
if Rails.env.development? && ENV["ANNOTATE_RAILS_SKIP_ON_DB_TASKS"].nil?
  require "annotate_rails"
  AnnotateRails::Core.load_rake_tasks
end
