# Changelog

## 0.1.0 (unreleased)

- Initial release.
- Modules: models, routes, controllers, callbacks, organize.
- Controller annotation modes: inline (default), summary, both.
- Model organization with associations-first section order, generated associations and
  validations, and a load-safety guard that skips files where reordering would move a
  definition after its use.
- Insert-only organization (`reorder_existing: false`): preserve statement order and
  add only section headers and generated lines.
- Default-off `view_components` module: ViewComponent class summary with slots, params,
  template, collection parameter, and previews. Optional Herb-powered static ERB call
  sites, with a guard that bypasses and reminds when Herb is unavailable.
- Console preview (`AnnotateRails.preview`, `preview_all`, `sections`) and
  `rails annotate_rails:preview[Model]` with `SECTION_ORDER`.
- Custom `section_order` persistence via manual YAML, `AnnotateRails.config.save`, or
  `AnnotateRails.organize.save`, with config backup and comment preservation.
- `rails g annotate_rails:install --preview` runs the initial pass without writing.
- `AnnotateRails.probe(Model)` prints columns, indexes, associations, and validations.
- `AnnotateRails.print_fixture(Model)` prints a model_probe-style fixture stub.
- Console aliases `Model.probe`, `Model.print_fixture`, and `Model.preview`, defined only
  when absent so model_probe's own methods take precedence.
- Optional Hirb console output via `console.hirb: true` and `--hirb`, with a missing-gem
  reminder and a guarded failure path.
- Backups, restore, dry-run, and check mode.
- Install generator, migration hook, and model/controller/scaffold generator hooks.
- Depends on annotaterb; no source copy and no namespace conflict.
