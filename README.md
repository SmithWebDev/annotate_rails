# annotate_rails

Annotate and organize Rails models, routes, controllers, and callbacks.

## Modules

| Module | What it writes | Default |
| --- | --- | --- |
| `models` | Model schema annotations via `annotaterb` | on |
| `routes` | Full route map in `config/routes.rb` | on |
| `controllers` | Route comments above controller actions | on, `inline` |
| `callbacks` | Callback summary block at the top of each model | on |
| `organize` | Model body organized under the 14 model_probe sections | on |

Each module can be disabled or run independently.

## Installation

```bash
bundle add annotate_rails
rails g annotate_rails:install
```

The installer writes `.annotate_rails.yml`, the migration hook, the generator hook,
and the `annotaterb` config if it is missing. It also adds `.annotate_rails/` to
`.gitignore` for backups.

## Usage

```bash
rails annotate_rails:all
rails annotate_rails:models
rails annotate_rails:routes
rails annotate_rails:controllers
rails annotate_rails:callbacks
rails annotate_rails:organize
```

Dry run and check:

```bash
DRY_RUN=1 rails annotate_rails:organize
rails annotate_rails:check
```

See the full documentation in the repository README.
