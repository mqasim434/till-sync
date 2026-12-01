# TillSync

Offline LAN point-of-sale. The **admin desktop** runs the host (Node.js, source of truth) and the full admin app. **Waiter tablets** run the separate TillSync Waiter app.

```
[Waiter tablet]  -- REST + WebSocket --  [LAN]  --  [Admin desktop: Flutter + Node host]
 local Drift DB + outbox                     mDNS: tillsync-host
                                             auto-print customer + kitchen
```

## Quick start

### 1. Host (Node.js)

```bash
cd server
npm install
npm run build   # produces dist/ for production auto-start
npm run dev     # or: npm start
```

On the **admin Windows laptop**, the Flutter desktop app will try to **auto-start** the host on launch (and restart it if health checks fail). For that to work:

1. Build the host once: `cd server && npm run build`
2. Keep the `server/` folder next to the app (dev: repo `server/`; packaged: place `server/` or `host/` beside the `.exe` with `dist/index.js` + `node_modules`)
3. Ensure `node` is on the system PATH

Tablets never start the host — only the counter PC does.

On first boot the host seeds a default admin user named `Admin` with PIN `1234`. It listens on `0.0.0.0:3000`, advertises as `tillsync-host`, and snapshots SQLite every 15 minutes into `server/backups/`.

| Variable | Default | Meaning |
|---|---|---|
| `PORT` | `3000` | HTTP + WebSocket port |
| `HOST` | `0.0.0.0` | Bind address |
| `LOCATION_NAME` | `TillSync` | Restaurant name on receipts / mDNS |
| `CUSTOMER_PRINTER` / `KITCHEN_PRINTER` | unset | ESC/POS paths |
| `LOG_LEVEL` | `info` | Pino log level |

### 2. Flutter workspace

From the repo root:

```bash
dart pub get
cd packages/tillsync_core
dart run build_runner build --delete-conflicting-outputs
```

**Admin (Windows counter PC):**

```bash
cd apps/admin
flutter run -d windows
```

**Waiter (Android tablet):**

```bash
cd apps/waiter
flutter run -d <android-tablet>
```

Pair to the host (auto-discovery or IP), then sign in with name + PIN. Admins on the counter PC get the full launcher. Waiters on tablets get menu + today's orders.

## Production deploy

See **[DEPLOY.md](DEPLOY.md)** for the full client-laptop + waiter-tablet install guide (build kit, folder layout, firewall, first login, backups, updates).

## Layout

```
pubspec.yaml              Dart pub workspace root
packages/tillsync_core/   Models, API, sync, Drift DB, providers
packages/tillsync_ui/     Tokens, fonts, widget kit, shared screens
apps/admin/               Admin desktop (Windows) — starts Node host
apps/waiter/              Waiter tablet (Android)
server/                   Node.js + Fastify host
DEPLOY.md                 Production deployment guide
```
