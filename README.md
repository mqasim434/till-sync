# TillSync

Offline LAN point-of-sale. Separate apps share `tillsync_core` / `tillsync_ui`. The **counter** Windows app starts the Node host (source of truth). Tablets and TVs never run the host.

```
[Waiter / Kitchen / Hall display]  -- REST + WS --  [LAN]  --  [Counter: Flutter + Node host]
 local cache / display queue                                 mDNS tillsync-host · SQLite · printers
```

## Layout

```
pubspec.yaml                 Dart pub workspace
packages/tillsync_core/      Models, API, sync, Drift, license helpers
packages/tillsync_ui/        Tokens, fonts, shared screens
apps/admin/                  Windows counter (starts host)
apps/admin/call_helper/      Windows helper for phone calls (docs/PHONE_CALLS.md)
apps/waiter/                 Android waiter tablet
apps/kitchen/                Android kitchen display
apps/hall_display/           Android TV hall queue
server/                      Node host (core + modules)
tools/license/               Sign / verify licenses
tools/build/                 Client packaging (Phase 8)
tools/dev/seed_demo.ts       Demo data for screenshots
docs/                        Modules, licensing, discovery, refactor plan
VERSION                      Single product version for all apps
```

## Quick start

### 1. Host

```bash
cd server
npm install
npm run build
npm run dev          # or: npm start
```

First-run admin: user **Admin**. PIN is `ADMIN_PIN` if set; otherwise **1234** in development, or a random 6-digit PIN in production (logged once on first boot — change it under Users). Port `3000`. Development unlocks modules via `TILLSYNC_MODULES` (see `server/test/setup.ts`).

Optional demo data:

```bash
npx tsx tools/dev/seed_demo.ts
# or wipe transactional rows first:
npx tsx tools/dev/seed_demo.ts --reset
```

### 2. Flutter workspace

```bash
dart pub get
cd packages/tillsync_core
dart run build_runner build --delete-conflicting-outputs
```

| App | Command |
|---|---|
| Counter | `cd apps/admin && flutter run -d windows` |
| Waiter | `cd apps/waiter && flutter run -d <android>` |
| Kitchen | `cd apps/kitchen && flutter run -d <android>` |
| Hall display | `cd apps/hall_display && flutter run -d <android-tv-or-emulator>` |

Pair each LAN app to the host (discovery or IP). Kitchen uses a kitchen/admin PIN. Hall display uses **Settings → Devices → Pair hall display** (6-digit code, no PIN).

Packaged counters prefer bundled `host/node/node.exe`; development falls back to PATH Node.

### 3. Root tooling

```bash
npm install
npx tsx tools/license/verify.ts --in path/to/client.license.json
npx tsx tools/build/build.ts --generic   # Windows: counter + host; also builds APKs
```

## Docs

| Doc | Topic |
|---|---|
| [DEPLOY.md](DEPLOY.md) | Install counter, tablets, TV; firewall; license import |
| [docs/LICENSING.md](docs/LICENSING.md) | Keygen, sign, verify, private key location |
| [docs/MODULES.md](docs/MODULES.md) | Catalog + how to add a module |
| [docs/LAN_DISCOVERY.md](docs/LAN_DISCOVERY.md) | mDNS / UDP discovery |
| [docs/TILLSYNC_MODULAR_REFACTOR.md](docs/TILLSYNC_MODULAR_REFACTOR.md) | Full modular plan |

## Checks

```bash
cd server && npm run typecheck && npm test
flutter analyze apps/admin apps/waiter apps/kitchen apps/hall_display packages/tillsync_core packages/tillsync_ui
flutter test packages/tillsync_core
```
