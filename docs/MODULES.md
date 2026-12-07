# TillSync modules

## Catalog

| id | Name | Server | Flutter | Depends on |
|---|---|---|---|---|
| `core` | Core POS | auth, users, products, orders, settings, print, WS, discovery, backup, devices, license | counter launcher + booth/menu/orders/users/settings/daily report | — |
| `waiter` | Waiter app | waiter role / device type | `apps/waiter` | core |
| `tables` | Halls and tables | floor routes | Tables screens + table picker | core |
| `kitchen` | Kitchen display | kitchen status routes + `order.kitchen` | `apps/kitchen` | core |
| `hall_display` | Hall order display | display pair/queue | `apps/hall_display` | kitchen |
| `inventory` | Stock and recipes | ingredients/recipes | Stock screen | core |
| `staff` | Staff and payroll | employees/attendance/salary | Staff screen | core |
| `expenses` | Expenses | expenses routes | Expenses screen | core |
| `reports` | Sales and analytics | analytics (not daily report) | Sales + Analytics | core |
| `rider`, `online_ordering`, `tax_*` | Reserved | — | Coming soon tiles | core |

All migrations always run. Disabled modules return **404** on their routes; core keeps working.

## Enablement

- Development: `TILLSYNC_MODULES=core,waiter,…` (see `server/test/setup.ts`).
- Production: signed license `modules` list (dependencies auto-expanded).

## How to add a module

### 1. Server

1. Create `server/src/modules/<id>/` with:
   - `manifest.ts` — `id`, `name`, `dependsOn`, optional `migrate`, `register`, `wsEvents`
   - `db.ts` — migrations (always invoked from `runModuleMigrations` or `manifest.migrate`)
   - `routes.ts` — Fastify plugin
   - `service.ts` — business logic
2. Register the manifest in `server/src/modules/registry.ts` `MODULE_CATALOG`.
3. Gate routes via the existing `gatedModule` wrapper in `server/src/routes/index.ts` (automatic when `register` is set).
4. Add tests under `server/test/`.

### 2. Counter UI (optional module screens)

1. Add an `AdminModule` in `apps/admin/lib/presentation/admin/admin_modules.dart` with the correct `moduleId`.
2. Launcher visibility uses `launcherTileKind` / `visibleLauncherModules` (license + per-user `allowed_modules`).

### 3. Separate Flutter app (device-specific)

1. Create `apps/<name>/` (Android / TV / …) in the pub workspace (`pubspec.yaml` workspace list).
2. Gate on `modulesProvider` / license like kitchen and hall_display.
3. Teach `tools/build/build.ts` `ANDROID_APPS` (or Windows) which license module unlocks the binary.

### 4. Docs and samples

Update this file, `tools/license/samples/dev-template.json`, and the Phase plan catalog if the sellable set changes.
