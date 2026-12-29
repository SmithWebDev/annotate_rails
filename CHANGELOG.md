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
- Backups, restore, dry-run, and check mode.
- Install generator, migration hook, and model/controller/scaffold generator hooks.
- Depends on annotaterb; no source copy and no namespace conflict.
