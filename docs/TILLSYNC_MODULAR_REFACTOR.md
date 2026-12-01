# TillSync modular platform: Cursor build plan

Repo: `mqasim434/till-sync` (after the v2 UI merge).
Goal: one codebase that produces a build of only the modules a client bought, unlocked by a signed license, with separate apps for counter, waiter, kitchen and hall display.

How to use this file:
1. Put it in the repo at `docs/TILLSYNC_MODULAR_REFACTOR.md`.
2. Put `tillsync-architecture.mdc` in `.cursor/rules/`.
3. Keep the UI design files local only: put the handoff folder at `tillsync-design/` in the repo root and keep it in `.gitignore` (Phase 1 adds the rule). Cursor can still read it from disk; Phases 5 to 7 point at its screens.
3. Run the phases below in order, one Cursor Agent chat per phase. Each phase starts with a prompt block to paste. Do not start a phase until the previous one builds and its checks pass. Commit and push yourself after each phase.

---

## 1. Decision: one app or separate apps?

**Separate apps, shared packages.** Turn `client/` into a Dart pub workspace (supported by your SDK `^3.8.0`, no Melos needed):

```
till-sync/
  pubspec.yaml                 workspace root (lists every package and app)
  packages/
    tillsync_core/             models, API client, discovery, WebSocket, sync engine + outbox,
                               Drift local DB, session and auth, license and module state, device id
    tillsync_ui/               tokens, fonts, widget kit (everything in shared_widgets/ui today)
  apps/
    admin/                     Windows. Admin launcher + all admin modules + starts the Node host
    waiter/                    Android tablet. Login, new order, my orders, tables
    kitchen/                   Android tablet. Kitchen display (KDS)
    hall_display/              Android TV box. Read-only order queue for customers
  server/                      Node host, split into core + modules
  tools/
    license/                   key generation, sign and verify license files
    build/                     build only the apps a license needs
```

Why separate apps instead of one app that changes by role:
- **Different devices and setup.** The TV app needs an Android TV (leanback) manifest, landscape lock, keep-awake and auto-start on boot. The kitchen tablet needs kiosk mode. The counter needs `window_manager`, the Node host, printers and the fingerprint scanner. One app would carry everything everywhere.
- **Safer.** A kitchen tablet can never become an admin screen, because the admin code is not in that app.
- **Sellable modules.** "Kitchen display" is a real app you install only for clients who paid for it, and the build script simply skips apps a license doesn't include.
- **Smaller, faster apps** on cheap tablets and TV boxes.
- **No duplicated code**, because everything shared lives in `tillsync_core` and `tillsync_ui`.

What stays as runtime gating (not separate builds): the admin modules inside the counter app (Tables, Stock, Staff, Expenses, Reports and so on). They are unlocked by the license and hidden when not licensed.

## 2. Module catalog

| Module id | Name | Server (Node) | Flutter | Depends on |
|---|---|---|---|---|
| `core` | Core POS (always on) | auth, users, products, categories, orders, settings, printing, WebSocket, discovery, backup, devices, license | counter: launcher, order booth, menu, orders, daily report, settings, users | none |
| `waiter` | Waiter app | waiter role, device type `waiter` | `apps/waiter` | core |
| `tables` | Halls and tables | `floor` routes | counter Tables screen, waiter Tables screen, table picker in order booth | core |
| `kitchen` | Kitchen display | kitchen status routes and events | `apps/kitchen`, kitchen status in counter Orders | core |
| `hall_display` | Hall order display | public queue route and event | `apps/hall_display` | kitchen |
| `inventory` | Stock and recipes | `inventory` routes, ingredient stock on order | counter Stock screen, recipe dialog | core |
| `staff` | Staff and payroll | `staff` routes, attendance, salary slips | counter Staff screen | core |
| `expenses` | Expenses | `expenses` routes | counter Expenses screen | core |
| `reports` | Sales and analytics | `analytics` routes except daily report | counter Sales and Analytics screens | core |
| `rider` | Rider app | reserved | reserved | core, cloud relay |
| `online_ordering` | Customer ordering | reserved | reserved | core, cloud relay |
| `tax_pra`, `tax_fbr`, `tax_zatca` | Tax integrations | reserved | reserved | core |

Reserved modules exist only as manifest entries (shown as "Coming soon"). Do not implement them in this plan.

## 3. License format

A license is a JSON file signed with Ed25519. The private key never enters the repo. The server holds the public key and is the only place that verifies it; apps read the result from the server.

```json
{
  "license_id": "TS-0007",
  "client_id": "demo-restaurant",
  "business_name": "Demo Restaurant",
  "issued_at": "2026-12-01T00:00:00Z",
  "valid_until": null,
  "trial": false,
  "plan": "offline_lan",
  "max_devices": 8,
  "modules": ["core", "waiter", "tables", "kitchen", "hall_display", "staff", "reports"],
  "branding": { "name": "Demo Restaurant", "phone": "0300 0000000", "address": "Main Bazaar", "accent": "#F2A541" },
  "signature": "<base64 Ed25519 signature of the canonical JSON without this field>"
}
```

Rules:
- Canonical JSON = keys sorted at every level, no whitespace, UTF-8. Sign and verify the same way in Node with `crypto.sign(null, data, key)` / `crypto.verify`.
- `valid_until: null` = perpetual (your one-time license). If set and passed: show a "Support expired" banner, keep working.
- `trial: true` with `valid_until` set: after expiry, block creating new orders (reports and settings still open). This supports "install free, pay after 2 weeks".
- No license or a bad signature: the host starts in **unlicensed mode** with `core` only and a banner "Not activated" on the launcher. Never crash or lock data.
- Branding from the license seeds settings on first activation only; after that the client may edit it in Settings.

---

## Phase 0. Safety net (do this yourself, no Cursor)

1. Make the GitHub repo **private**. It is public now, and from Phase 4 it holds your licensing code.
2. `git tag v1.0-before-modular && git push --tags` as a restore point.
3. `git checkout -b platform`. All phases happen on this branch.
4. Confirm `cd server && npm test` and `cd client && flutter test` pass before starting.

---

## Phase 1. Flutter workspace with shared packages and the admin app

```
Read docs/TILLSYNC_MODULAR_REFACTOR.md sections 1 and 2. Do Phase 1 only.

Restructure the Flutter code into a Dart pub workspace without changing behaviour:

1. Create a root pubspec.yaml (name: tillsync_workspace, publish_to: none, environment sdk ^3.8.0) with a workspace: list of packages/tillsync_core, packages/tillsync_ui and apps/admin (folder name admin, not counter).
2. Create packages/tillsync_core and move into it: domain/ (models, pin_auth, outbox_policy, floor_selection, ingredient_qty, stock_availability, validation_limits), data/api, data/sync, data/local_db (Drift, keep build_runner working in this package), data/prefs, data/audio, data/biometrics, device.dart, and the providers from providers.dart that are not app specific. Export them from lib/tillsync_core.dart.
3. Create packages/tillsync_ui and move theme/ (tillsync_tokens.dart, app_theme.dart), presentation/shared_widgets/ui/, app_logo.dart, product_photo.dart, status_bar.dart, top_bar.dart and the fonts. Export from lib/tillsync_ui.dart. The fonts must be declared in this package and referenced with package: so every app gets them.
4. Delete the legacy client/lib/ui/ folder (old theme and widgets) after replacing any remaining imports with tillsync_ui equivalents.
5. Move what remains of client/ (main.dart, app.dart, presentation/admin, presentation/auth, presentation/waiter, data/host, menu_order_builder.dart, windows/, android/, assets/) to apps/admin. The counter app keeps both admin and waiter flows for now.
6. Each package and app gets resolution: workspace in its pubspec. Move tests to the package that owns the code under test.
7. Update README.md, DEPLOY.md and any scripts that reference client/.
8. Rewrite .gitignore for the new layout (build, .dart_tool, ephemeral and local.properties entries for every app and package under apps/ and packages/) and add tillsync-design/ so the local design files are never committed. Remove the old client/tillsync-design entry.

Acceptance: dart pub get at the root works; dart run build_runner build in packages/tillsync_core works; flutter test passes in each package; flutter run -d windows in apps/admin behaves exactly as before; flutter build apk in apps/admin still builds. Do not change any UI or logic.
```

## Phase 2. Separate waiter app

```
Read docs/TILLSYNC_MODULAR_REFACTOR.md. Do Phase 2 only.

1. Create apps/waiter (Android, landscape tablet) as a workspace member using tillsync_core and tillsync_ui. Application id com.tillsync.waiter, app name "TillSync Waiter".
2. Move presentation/waiter/ (waiter_shell, waiter_menu_screen, waiter_orders_screen), the host setup, QR and manual host screens, and the login screen variant it needs into apps/waiter. Shared screens used by both apps (host setup, QR scan, login) move to a new packages/tillsync_ui/lib/screens/ or stay in core if they hold no UI.
3. Move menu_order_builder.dart into tillsync_ui if both apps use it; otherwise keep one copy where it is used.
4. apps/waiter must never start the Node host and must not depend on window_manager.
5. In apps/admin remove the waiter tablet flow: on Android the counter app is no longer supported (show a short "Install TillSync Waiter on tablets" screen). Keep WaiterOnDesktopScreen for a waiter who logs in on the counter PC.
6. If a user with role admin logs in on the waiter app, keep the current AdminOnTabletScreen behaviour.
7. Add apps/waiter to the root workspace and to README.

Acceptance: apps/waiter pairs with the host, logs in, takes and syncs orders with the outbox exactly as the old tablet flow did; apps/admin on Windows unchanged.
Also change the admin app's Android and Windows identifiers from com.airafy.tillsync_client to com.tillsync.admin.
```

## Phase 3. Server split into core and modules

```
Read docs/TILLSYNC_MODULAR_REFACTOR.md sections 2 and 3. Do Phase 3 only. Server code only.

1. Create server/src/modules/registry.ts with a ModuleManifest type:
   { id, name, dependsOn: string[], reserved?: boolean, register?(app: FastifyInstance): Promise<void>, migrate?(db): void, wsEvents?: string[] }
   and the full catalog from section 2 (reserved modules with reserved: true and no register).
2. Move route files into folders:
   server/src/core/ for auth, users, products, categories, orders, settings (and their services: authService, orderService, printService, receiptAssets, windowsPrinter, discoveryService, backupService, syncPush, ws/).
   server/src/modules/tables (floor), inventory (inventory + inventoryService), staff, expenses, reports (analytics routes except the daily report endpoint, which moves to core).
   Each module folder has manifest.ts exporting its ModuleManifest.
3. Split db.ts (1832 lines): core tables and migrations stay in server/src/core/db/; each module's tables, queries and migrations move to modules/<id>/db.ts. All migrations of all modules always run at startup (so turning a module on later never needs a data migration). Keep schema_version handling working so a database created by the current version upgrades cleanly (test with a database created from the v1.0-before-modular tag).
4. Replace registerRoutes with a loader: always register core routes, then for each enabled module (from the license, Phase 4; for now from an env var TILLSYNC_MODULES, default = all non-reserved) check dependsOn and call register. A disabled module's routes are not registered at all, so calls return 404.
5. Add a guard helper requireModule(id) for core routes that touch a module (for example table_id on orders requires tables; ingredient deduction on order requires inventory). When the module is off, skip that behaviour instead of failing.
6. /api/health features must list enabled module ids plus the existing feature flags. Bump API_VERSION to 7.
7. Keep all existing endpoints, payloads and WebSocket events the same for enabled modules.

Acceptance: npm run typecheck and npm test pass; with TILLSYNC_MODULES=core,waiter the tables, inventory, staff, expenses and analytics routes return 404 and orders still work; with all modules on, the counter app works exactly as before.
```

## Phase 4. License: tooling, verification, devices

```
Read docs/TILLSYNC_MODULAR_REFACTOR.md section 3. Do Phase 4 only.

Tooling (tools/license, TypeScript, run with npx tsx):
1. keygen.ts: creates an Ed25519 key pair, writes private key to a path I give (default ~/.tillsync/license_private.pem, never inside the repo) and prints the public key.
2. sign.ts --in client.json --key <private.pem> --out client.license.json: validates fields with zod, canonicalises, signs, writes the file.
3. verify.ts: verifies a license file with the public key.
4. canonical.ts shared by server and tools. Add .gitignore rules for *.pem and *.license.json except tools/license/samples/.
5. tools/license/samples/: an unsigned dev template and a README with the commands.

Server:
1. Embed the public key in server/src/core/license/publicKey.ts.
2. license.ts: load the license from the data folder (next to the SQLite db) at startup, verify, compute enabled modules (license modules + dependencies + core), expiry state (active, support_expired, trial_expired), and replace the TILLSYNC_MODULES env var from Phase 3 (keep the env var only when NODE_ENV=development).
3. Routes: GET /api/license (public summary: license_id, business_name, plan, modules, max_devices, valid_until, trial, state, devices_used), POST /api/license (admin only, upload a license file, verify, save, reload modules without restart where possible, otherwise ask the client to restart the host), GET /api/modules (full catalog with state: active, not_in_license, reserved).
4. Unlicensed mode: core only, state "unlicensed". Trial expired: order creation returns 403 with code TRIAL_EXPIRED; everything else works.
5. Devices: new devices table (device_id, app: counter | waiter | kitchen | display, name, user_id, first_seen, last_seen, revoked). Every app sends X-Device-Id and X-App headers on REST and on the WebSocket hello. On first sight register the device; if active devices exceed max_devices reject with 403 DEVICE_LIMIT. Routes: GET /api/devices, POST /api/devices/:id/revoke (admin).
6. On first successful license activation, copy branding into settings if those settings are empty.

Client (tillsync_core): generate a persistent device id, send the headers from the API client and WebSocket, add LicenseState and ModulesState providers loaded from /api/license and /api/modules and refreshed on reconnect.

Acceptance: unit tests for canonicalise, sign and verify (including a tampered file); host starts unlicensed without a file; uploading a signed license with modules [core, waiter] hides the other modules' routes; ninth device gets DEVICE_LIMIT with max_devices 8.
```

## Phase 5. Module gating in the apps

```
Read docs/TILLSYNC_MODULAR_REFACTOR.md. Do Phase 5 only.

1. apps/admin: admin_modules.dart becomes the client side of the catalog. Each AdminModule gets a moduleId (core, tables, inventory, staff, expenses, reports) and the launcher, dock and window list show only modules active in ModulesState. Modules not in the license but not reserved show as the dashed "add on" tile that opens Settings > License and modules. Reserved ones show nowhere except that settings page.
2. Settings > License and modules: real data from /api/license, /api/modules and /api/devices: license card (state, plan, devices used), module cards with Active / Not in license / Coming soon, "Import license file" (file_picker, then POST /api/license), devices list with revoke. Match the existing design screen Modules.png.
3. Banners on the launcher menu bar: Not activated, Support expired, Trial expired (with the order booth disabled in that case).
4. Per user allowed apps: add allowed_modules (JSON array, null = role default) to users on the server; Users screen checkboxes from the design save it; the launcher also filters by it. Admin always sees Settings.
5. apps/waiter: if the waiter module is not active, show "Waiter app is not included in this license" after pairing. Hide the Tables screen when tables is off (order without table selection, as takeaway or a free text table number).
6. Order booth and orders: hide table pickers when tables is off, hide stock badges when inventory is off.

Acceptance: with a license of [core] the counter shows only core apps and the waiter app refuses; with all modules everything matches today's behaviour.
```

## Phase 6. Kitchen module and kitchen app

```
Read docs/TILLSYNC_MODULAR_REFACTOR.md and look at tillsync-design/screens/kitchen-display/Kitchen.png and Kitchen.html. Do Phase 6 only.

Server (server/src/modules/kitchen):
1. Migration: add to orders kitchen_status TEXT NOT NULL DEFAULT 'queued' (queued, preparing, ready, served), kitchen_started_at, kitchen_ready_at, kitchen_served_at; add optional station TEXT to categories (grill, karahi, tandoor, null = all).
2. Routes (kitchen module): GET /api/kitchen/tickets?station= (open orders not served and not cancelled, with items, ordered by created_at), PATCH /api/kitchen/tickets/:orderId { status } with allowed transitions queued -> preparing -> ready -> served (and back one step to undo), recording timestamps and the user.
3. WebSocket event order.kitchen { order_id, kitchen_status, display_no, at } broadcast on every change, plus the existing order.updated.
4. New user role 'kitchen' (server types, users routes, PIN login). Kitchen users can only call kitchen routes.
5. Setting kitchen_print_mode: always | when_no_kds | never, so kitchen paper tickets stay as a fallback.

apps/kitchen (Android tablet, landscape, application id com.tillsync.kitchen):
1. Pair to host (reuse host setup), PIN login for kitchen role, then straight into the kitchen display. Keep screen on, immersive mode, block back to login except via a long press on the header plus admin PIN.
2. Kitchen display as in Kitchen.png: dark kdsBg, columns New / Preparing / Ready, ticket header colour by state, red after 10 minutes (setting), station chips, big buttons Start cooking, Mark ready, Bump (served). Live updates over WebSocket, refetch on reconnect, play a sound on new ticket (reuse the order alert player).
3. If the host is unreachable show a clear offline banner and keep the last tickets visible.

Counter app: show kitchen status pills in Orders and on table cards, and let the admin set the status manually from the order detail when the kitchen module is on.
Waiter app: show "Ready to serve" from kitchen_status ready, with Mark served.

Acceptance: an order from the waiter app appears on the kitchen tablet within a second; Start, Ready and Bump update the counter and waiter apps live; with kitchen off, nothing about kitchen status is shown and printing behaves as today.
```

## Phase 7. Hall display module and TV app

```
Read docs/TILLSYNC_MODULAR_REFACTOR.md. Do Phase 7 only. There is no design screen for this app yet: follow the tokens and widget style from tillsync_ui and the layout described here.

Server (server/src/modules/hall_display, depends on kitchen):
1. Display pairing without PIN: admin creates a display in Settings > Devices ("Pair hall display"), the host returns a one-time pairing code shown as a QR and a 6 digit code. The TV app exchanges it at POST /api/display/pair for a long-lived display token tied to its device id (app = display). Admin can revoke it.
2. GET /api/display/queue (display token only): today's orders with display_no, kitchen_status in preparing or ready, order_type, and ready_at. No prices, no customer names, no phone numbers.
3. WebSocket: displays receive only order.kitchen events (filter on the server by device app type).
4. Settings: hall_display_show_minutes (how long a ready order stays, default 10), hall_display_message (footer text).

apps/hall_display (Android TV, application id com.tillsync.display):
1. Android TV manifest: leanback launcher intent, touchscreen not required, landscape only, keep screen on, start on boot (BOOT_COMPLETED receiver), D-pad friendly pairing screen.
2. Layout at 1920x1080: TillWallpaper top band with restaurant logo and name (from settings), then two big columns "Now preparing" and "Ready to collect" with large display numbers (Space Grotesk, ready numbers in the accent colour), newest ready number briefly highlighted with a chime, footer message and clock.
3. Reconnect forever with backoff; if offline for more than 30 seconds show a small "Reconnecting" pill but keep the last state.

Acceptance: marking an order ready on the kitchen tablet shows its number in Ready on the TV within a second; it disappears after the configured minutes or when bumped.
```

## Phase 8. Packaging and build of selected modules

```
Read docs/TILLSYNC_MODULAR_REFACTOR.md. Do Phase 8 only.

1. Bundle Node with the counter app: ship a portable node.exe (pinned version, downloaded by the build script) inside the Windows build folder under host/node/, plus host/dist and host/node_modules (production install, better-sqlite3 prebuilt for that Node version). HostProcessService must prefer the bundled node.exe and fall back to PATH only in development.
2. tools/build/build.ts --license <file.license.json> [--out dist/<client_id>] [--version x.y.z]:
   - verifies the license with the public key,
   - always builds apps/admin for Windows with the bundled host and places the license file in the host data folder,
   - builds apps/waiter APK only if waiter is in the license, apps/kitchen APK only if kitchen is, apps/hall_display APK only if hall_display is,
   - writes dist/<client_id>/README.txt with install steps for each built app, and zips each app,
   - --generic builds every app with no license (activated later from Settings).
3. Optional branding for custom builds: --brand-name and --brand-icon pass app name and launcher icon to the Android apps (use flavors or a generated resource overlay) and the window title of the counter app. Default is TillSync branding.
4. GitHub Actions workflow .github/workflows/build-client.yml with workflow_dispatch inputs: license (base64 of the license file) or generic: true, version. Windows runner builds the counter, Ubuntu runner builds the needed APKs, artifacts uploaded per app. Never store the private key in the repo or the workflow; the license file arrives already signed.
5. Version: one version number for all apps from a root VERSION file, shown in Settings and in /api/health.

Acceptance: build.ts with a [core, waiter] license outputs only the counter zip and the waiter APK; with all modules it outputs four apps; the counter starts the bundled host on a PC with no Node installed.
```

## Phase 9. Cleanup, tests and docs

```
Read docs/TILLSYNC_MODULAR_REFACTOR.md. Do Phase 9 only.

1. Remove dead code from the move (unused imports, old navigation, duplicate widgets). flutter analyze clean in every package and app, npm run typecheck clean.
2. Tests: server tests for module loader (dependencies, disabled routes 404), license states, device limit, kitchen transitions, display queue privacy (no prices or names). Flutter tests for ModulesState filtering of launcher modules and allowed_modules.
3. Docs: README (new layout and how to run each app), DEPLOY.md (install per app, pairing the kitchen tablet and the TV box, importing a license), docs/LICENSING.md (keygen, sign, verify, where the private key lives), docs/MODULES.md (catalog and how to add a module: manifest, routes, migrations, client module entry).
4. Seed script: tools/dev/seed_demo.ts that fills a fresh host with a demo menu, halls, tables, staff and a week of orders, for demos and screenshots.
```

---

## Notes for you (not for Cursor)

- Keep the private signing key outside the repo and back it up. If you lose it you can't issue licenses; if it leaks anyone can.
- TillSync Control (the portal) later only needs to produce the same license JSON and trigger the Phase 8 workflow.
