# annotate_rails

Annotate and organize Rails models, routes, controllers, callbacks, and view components.

`annotate_rails` combines five annotation surfaces and one structural organizer behind
a single install. It depends on [`annotaterb`](https://github.com/drwl/annotaterb) for
model, route, fixture, test, factory, and serializer annotations, so there is only one
`AnnotateRb` copy in the bundle and no namespace conflict.

## Modules

| Module | What it writes | Default |
| --- | --- | --- |
| `models` | Schema annotations on models, plus fixtures/tests/factories/serializers per `.annotaterb.yml` | on |
| `routes` | Full route map in `config/routes.rb` | on |
| `controllers` | Route comments above controller actions | on, `inline` |
| `callbacks` | Effective callback summary block above each model | on |
| `view_components` | ViewComponent class summary, optional ERB call sites | **off** |
| `organize` | Model body grouped under the 14 model_probe sections | on |

Each module can be disabled or run alone:

```bash
rails annotate_rails:all
rails annotate_rails:models
rails annotate_rails:routes
rails annotate_rails:controllers
rails annotate_rails:callbacks
rails annotate_rails:view_components
rails annotate_rails:organize
```

## Installation

```ruby
# Gemfile
group :development do
  gem "annotate_rails"
end
```

```bash
bundle install
rails g annotate_rails:install
```

The installer writes:

- `.annotate_rails.yml`
- `lib/tasks/annotate_rails.rake` (the `db:migrate` hook)
- `config/initializers/annotate_rails.rb` (the `rails g model/controller/scaffold` hooks)
- `.annotaterb.yml` if it is missing
- `.annotate_rails/` in `.gitignore` for backups

Options:

```bash
rails g annotate_rails:install --only=models,controllers
rails g annotate_rails:install --skip-callbacks --skip-organize
rails g annotate_rails:install --controller-annotations=summary
rails g annotate_rails:install --view-components
rails g annotate_rails:install --only=view_components
rails g annotate_rails:install --preview
rails g annotate_rails:install --hirb
rails g annotate_rails:install --skip-initial-run
```

If `lib/tasks/annotate_rb.rake` already exists, remove it. `annotate_rails` runs
`annotaterb` itself, and keeping both hooks double-runs the annotation pass.

## Controller annotations

Three modes, set in `.annotate_rails.yml`:

```yaml
controller_annotations: inline   # inline | summary | both
```

- `inline` (default): one route comment above each public action.
- `summary`: one class-level block above the controller, with filters and a route table.
- `both`: both.

Inline output:

```ruby
class NotesController < ApplicationController
  # GET /notes (notes_path)
  def index
  end

  # PATCH /notes/:id (note_path)
  # PUT /notes/:id (note_path)
  def update
  end
end
```

Summary output:

```ruby
# == Controller Information
#
# Controller: NotesController
# Parent:     ApplicationController
#
# Filters:
#   before_action :set_note, only: %i[show edit update destroy]
#
# Routes:
#   Action   Verb    URI Pattern        Helper
#   index    GET     /notes             notes_path
#   show     GET     /notes/:id         note_path
#   update   PATCH   /notes/:id         note_path
#   update   PUT     /notes/:id         note_path
#
```

The generator also removes Rails scaffold-style route comments (`# GET /notes or
/notes.json`) when it writes its own, so the two do not stack.

## View components (default off)

The `view_components` module annotates ViewComponent classes. It is off by default
because not every app uses ViewComponent.

```yaml
modules:
  view_components: true

view_components:
  call_sites: true   # requires herb; bypassed when unavailable
  max_call_sites: 20
  skip: []            # class names to skip
```

Enable it at install time with `--view-components` or `--only=view_components`.

```ruby
# == Component Information
#
# Component:  ButtonComponent
# Parent:     ViewComponent::Base
# Template:   app/components/button_component.html.erb
# Collection: :button
#
# Slots:
#   renders_many :actions
#   renders_one  :icon
#
# Params:
#   label:
#   variant: :primary
#
# Previews:
#   test/components/previews/button_component_preview.rb (default, with_icon)
#
# Call sites:
#   app/views/pages/home.html.erb:3
#
# == End Component Information
```

The module reads `ViewComponent::Base.descendants`, `registered_slots`, `sidecar_files`,
the `initialize` parameter list (with Prism for defaults), `with_collection_parameter`,
and `ViewComponent::Preview.all`.

### Herb guard

`call_sites: true` tries to load `herb`. If Herb is available, ERB/Herb templates under
`app/views` and `app/components` are scanned for static calls such as
`render ButtonComponent.new(...)` and `render ButtonComponent.with_collection(...)`.

If Herb is not available, the class summary is still written, the Call sites section is
omitted, and the module prints a reminder to add `gem "herb"` (Ruby >= 3.3) or set
`view_components.call_sites: false`. Disabling call sites also disables the reminder.

Limits:

- ViewComponent only.
- ERB/Herb templates only. Slim, Haml, and Phlex call sites are not indexed.
- Static render targets only. `render @component` and `render component` are skipped.
- No template files are modified; only the component class gets the summary block.

## Model organization

The organizer groups top-level class statements into this order:

| Order | Section |
| --- | --- |
| 1 | extends |
| 2 | includes |
| 3 | constants |
| 4 | attrs |
| 5 | enums |
| 6 | associations |
| 7 | validations |
| 8 | callbacks |
| 9 | scopes |
| 10 | additional config |
| 11 | class methods |
| 12 | public instance methods |
| 13 | protected instance methods |
| 14 | private instance methods |

Associations come before validations because `belongs_to` is both structure and an
implicit presence validation. Rails has no official macro-order rule; the order is
configurable:

```yaml
organize:
  section_order:
    - extends
    - includes
    - constants
    - attrs
    - enums
    - validations
    - associations
    - callbacks
    - scopes
    - additional_config
    - class_methods
    - public_instance_methods
    - protected_instance_methods
    - private_instance_methods
```

The organizer also adds missing `belongs_to` lines and presence/length validations
from the schema, deduplicated against what is already in the file. It preserves
comments, multiline statements, heredocs, Sorbet `sig` blocks, and method visibility.
Running it twice is a no-op.

### Load-safety guard

Ruby class bodies execute top to bottom. The organizer skips a file rather than
reorder it when the move could change class-load behavior. The concrete case:

```ruby
class User < ApplicationRecord
  def self.roles = %w[admin member]
  validates :role, inclusion: { in: roles }
end
```

The canonical order would move `class << self` below validations, so `roles` would be
undefined when `validates` evaluates its options. The organizer reports the file and
symbol, leaves the file unchanged, and the other modules still annotate it.

The guard also flags class-level `class_eval`, `module_eval`, `define_method`, `send`,
and `const_set`. To override deliberately:

```yaml
organize:
  preserve_order_sensitive: false
```

### Insert-only mode

Set `reorder_existing: false` to keep every existing statement exactly where it is.
The organizer only adds section headers for sections that contain code, plus missing
generated associations and validations. It never moves, deletes, or reorders a
statement.

```yaml
organize:
  reorder_existing: false
```

```ruby
class User < ApplicationRecord
  # validations ..............................................................
  validates :name, presence: true

  # associations .............................................................
  belongs_to :account
end
```

Because code does not move, headers follow the current source order rather than the
canonical order, and empty sections are omitted. The mode is reversible by removing
the generated lines. Use `modules.organize: false` to disable the organizer entirely.

## Console preview and custom section order

Preview runs the same organizer in memory and prints the result. It never writes.

```ruby
AnnotateRails.preview(User)
AnnotateRails.preview(User, section_order: [...])
AnnotateRails.preview(User, insert_only: true)
AnnotateRails.preview_all
AnnotateRails.sections
AnnotateRails.probe(User)
AnnotateRails.print_fixture(User)
```

In the console, `User.probe`, `User.print_fixture`, and `User.preview` are installed as
model-level aliases. They are defined only when the method is not already present, so
model_probe's own methods win if both gems are installed. The namespaced forms remain
available everywhere, including `rails runner`.

From the shell:

```bash
rails annotate_rails:preview[User]
SECTION_ORDER=extends,includes,constants,attrs,enums,associations,validations,callbacks,scopes,additional_config,class_methods,public_instance_methods,protected_instance_methods,private_instance_methods \
  rails annotate_rails:preview[User]
```

`--preview` at install time runs the initial pass in dry-run mode and writes no model
files.

### Persisting a custom order

Three ways, all ending at the same `.annotate_rails.yml`:

1. Copy the YAML block printed by `AnnotateRails.preview` into the file.
2. Use the config object:

   ```ruby
   AnnotateRails.config.section_order = [...]
   AnnotateRails.config.save
   ```

3. Use the organize shortcut:

   ```ruby
   AnnotateRails.organize.section_order = [...]
   AnnotateRails.organize.save
   ```

`save` validates that all 14 sections appear exactly once, preserves the rest of
`.annotate_rails.yml` and comments outside the `section_order` block, and backs up the
previous config under `.annotate_rails/backups/config/`. It does not apply the order;
run `rails annotate_rails:organize` or `db:migrate`.

### Console probe

`AnnotateRails.probe(User)` prints columns (primary key first), indexes, actual
associations, and validations. `AnnotateRails.print_fixture(User)` prints a
model_probe-style fixture stub. Both are read-only and do not depend on Hirb.

### Optional Hirb

Hirb table output is optional and off by default:

```yaml
console:
  hirb: true
```

Add `gem "hirb"` to the app, or pass `--hirb` to the installer. At console startup the
gem tries `require "irb"`, `require "hirb"`, and `Hirb.enable`. If Hirb is missing, it
prints a one-line reminder; if Hirb raises, it prints a warning and the console
continues. Hirb 0.7.3 is unmaintained, so the guard keeps it from breaking the console.

## Backups, dry run, and check

Backups are on by default and live outside every autoload path:

```
.annotate_rails/backups/<timestamp>/app/models/user.rb
```

```yaml
organize:
  backup: true
  backup_dir: .annotate_rails/backups
  backup_limit: 10
```

```bash
rails annotate_rails:backups:list
rails 'annotate_rails:restore[app/models/user.rb]'
DRY_RUN=1 rails annotate_rails:organize
rails annotate_rails:check
```

`check` exits non-zero when organize, controller, or callback annotations are stale.
Annotaterb's models/routes passes are skipped in dry-run mode.

## Hooks

- `db:migrate`, `db:rollback`, and the related migration tasks run every enabled module.
- `rails g model` organizes the new model file immediately.
- `rails g controller` annotates the new controller after its routes are added.
- `rails g scaffold` / `resource` organize the model and annotate the generated controller.

```bash
ANNOTATE_RAILS_SKIP_ON_DB_TASKS=1 rails db:migrate
```

## Updating annotaterb

The gem depends on `annotaterb ~> 4.26` and calls its public runner. Upstream updates
flow through Bundler:

```bash
bundle update annotaterb
```

The gem repository also ships `rake annotate_rails:upstream_check`, which compares the
latest RubyGems release to the gemspec constraint and fails when a bump is needed. The
weekly GitHub workflow runs it.

A copied source tree would duplicate `AnnotateRb` and collide with `annotaterb`. The
dependency is deliberate.

## Development

Development requires Ruby 3.3+ because the test suite includes Herb. The published gem
still runs on Ruby 3.2; only call-site indexing needs 3.3+.

```bash
bundle install
bundle exec rake test
```

The suite covers config, route mapping, controller modes, model metadata, model
organization and guards, callbacks, backups, and the module runner. The end-to-end
flow is also verified against a generated Rails application.

## Credits

See [CREDITS.md](CREDITS.md). MIT licensed.
