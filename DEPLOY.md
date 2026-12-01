# TillSync — Final Deployment Guide

Offline LAN POS. One **counter Windows laptop** runs the admin app + Node host. **Waiter tablets** only run the Flutter client.

```
[Waiter tablet]  -- REST + WebSocket --  [LAN]  --  [Counter PC: tillsync_client.exe + Node host]
 local cache + outbox                              mDNS: tillsync-host
                                                   SQLite + printers + backups
```

---

## Roles

| Device | Install | Does |
|---|---|---|
| Counter Windows laptop | Flutter Windows app + Node.js + `server/` | Source of truth, prints bills, admin UI |
| Waiter Android tablet | Release APK | Place orders only (no host, no charges) |

Tablets must **never** run the Node host.

---

## Part 1 — Build the kit (on your development PC)

### Prerequisites

- Node.js **LTS** (18+)
- Flutter SDK (stable, with Windows + Android toolchains)
- For Android APK: Android SDK / accepted licenses

### 1. Build the host

```bash
cd server
npm install
npm run build
```

Confirm:

- `server/dist/index.js` exists
- `server/node_modules/` is present (needed on the client PC)

### 2. Build the Windows admin app

```bash
dart pub get
cd packages/tillsync_core
dart run build_runner build
cd ../../apps/admin
flutter build windows --release
```

Release folder:

`apps/admin/build/windows/x64/runner/Release/`

Contains `tillsync_client.exe` (or the admin runner name) plus required DLLs and `data/`.

### 3. Build the waiter APK (optional)

```bash
cd apps/admin
flutter build apk --release
```

APK:

`apps/admin/build/app/outputs/flutter-apk/app-release.apk`

### 4. Assemble a deploy zip

Create a folder like `TillSync-Deploy/` :

```
TillSync-Deploy/
  tillsync_client.exe
  flutter_windows.dll
  ... (ALL files from Release/)
  data/
  server/
    dist/
    node_modules/
    package.json
    package-lock.json
    .env.example          (optional)
  waiter/
    app-release.apk       (optional)
  Node-LTS-installer.msi  (optional, take offline)
```

**Important:** copy the **entire** `Release` directory contents. Missing DLLs will crash on launch.

Zip `TillSync-Deploy/` and copy it to the client laptop (USB / cloud).

---

## Part 2 — Install on the counter laptop

### 1. Install Node.js **22 LTS** (important)

Install from https://nodejs.org — choose **22.x LTS**, not Node 24.

Open a **new** Command Prompt and verify:

```bat
node -v
```

Must show `v22.x.x`. Node 24 breaks `better-sqlite3` without extra build tools.
### 2. Unpack the app

Example layout:

```
C:\TillSync\
  tillsync_client.exe
  flutter_windows.dll
  ...
  data\
  server\
    dist\index.js
    node_modules\
    package.json
```

The app looks for a folder named `server`, `host`, or `tillsync-host` next to the `.exe` (or a few parents up). Keep `server` beside the exe.

### 3. Windows Firewall

Allow inbound **TCP 3000** (API/WebSocket) and **UDP 41234** (auto-discovery) on **Private** networks so tablets can reach the host and find it after IP changes.

Quick (Admin PowerShell):

```powershell
New-NetFirewallRule -DisplayName "TillSync Host TCP" -Direction Inbound -Protocol TCP -LocalPort 3000 -Action Allow -Profile Private
New-NetFirewallRule -DisplayName "TillSync Host Discovery UDP" -Direction Inbound -Protocol UDP -LocalPort 41234 -Action Allow -Profile Private
```

### 4. Network (critical for stable tablet pairing)

- Counter PC and tablets on the **same Wi‑Fi / LAN** (same SSID, not guest)
- Prefer a **DHCP reservation / static IP** for the counter PC (belt-and-suspenders)
- **Disable AP / client isolation** on the router — if isolation is on, tablets cannot see the PC at all (QR and discovery both fail)
- Avoid guest Wi‑Fi that blocks device-to-device traffic
- After first pair, tablets remember a stable **host ID** and rediscover the PC automatically when its IP changes (UDP + mDNS). QR is only for first setup or when discovery is blocked.

### 5. First launch

1. Run `tillsync_client.exe`
2. The app auto-starts the Node host (`http://127.0.0.1:3000`)
3. Pair / connect to local host if prompted
4. Sign in:
   - Name: **`Admin`**
   - PIN: **`1234`**
5. Immediately change the Admin PIN (Users / Settings as available)

Health check (optional):

```bat
curl http://127.0.0.1:3000/api/health
```

Expected: `{"ok":true,"service":"tillsync-host",...}`

If the host fails to start, check:

- `server\dist\index.js` exists
- Node is on PATH
- `server\logs\host-launch.log` (if present)

### 6. Configure the restaurant

In the admin app:

1. **Settings** — restaurant name, phone, address, currency, printers, bank QR
2. **Products / Categories** — menu
3. **Halls & Tables** — dining layout
4. **Users** — waiters (name + PIN)
5. **Order booth** — confirm tablet / online / all-orders flow

Printer tips:

- Set your USB thermal printer (e.g. POS-80) as the **Windows default printer**
- TillSync always prints to that default — no printer path in Settings
- **Print bill** sends **2 slips**: customer receipt + kitchen ticket
- Use **Test print** in Settings to verify

---

## Part 3 — Install waiter tablets

1. Enable install from unknown sources (or use your MDM)
2. Install `app-release.apk`
3. Open TillSync
4. First pairing (pick one):
   - **Scan host QR** from Settings → Network & Pairing on the counter PC (recommended)
   - Or tap **Find host on Wi‑Fi**
   - Or type the counter LAN IP (e.g. `192.168.1.50`)
5. Sign in with a **waiter** account

After that, tablets keep a stable **host ID**. If the counter PC gets a new IP, they reconnect automatically — no rescanning.

Waiters place orders only. Service/delivery charges are added on the counter **Order booth**, then Print bill.

---

## Day-one checklist

- [ ] `node -v` works on counter PC
- [ ] `C:\TillSync\server\dist\index.js` exists
- [ ] App launches and `/api/health` returns OK
- [ ] Firewall allows TCP 3000 + UDP 41234 (Private)
- [ ] Admin PIN changed from `1234`
- [ ] Products, halls/tables, waiters configured
- [ ] Printers print customer + kitchen slips
- [ ] Tablet pairs once (QR or Find host) and places an order
- [ ] Order appears under **Tablet orders** (booth)
- [ ] Add charges → Print bill → order moves to **All orders**
- [ ] (Optional) Change counter PC IP / renew DHCP — tablet reconnects without rescanning QR

---

## Daily / ongoing operations

### Backups

Host writes SQLite snapshots every **15 minutes** to:

`server/backups/`

Copy that folder off-site (USB / cloud) regularly. Also keep a copy of `server/data/` (live DB) after closing the app.

### Updates

On your build PC:

1. Rebuild host (`npm run build`) and Windows app / APK
2. On site: **quit TillSync** (stops using the host)
3. Replace exe folder files + `server\dist` (and `node_modules` if dependencies changed)
4. Do **not** overwrite `server\data\` or `server\backups\` unless restoring intentionally
5. Relaunch `tillsync_client.exe`

### Host port

Default production port is **3000** (Flutter auto-start sets `PORT=3000`).

Optional env vars (set in the environment before launch, or document for support):

| Variable | Default | Meaning |
|---|---|---|
| `PORT` | `3000` | HTTP + WebSocket |
| `HOST` | `0.0.0.0` | Bind address |
| `LOCATION_NAME` | from settings / env | Display / mDNS label |
| `CUSTOMER_PRINTER` / `KITCHEN_PRINTER` | unset | ESC/POS interfaces |
| `LOG_LEVEL` | `info` | Host logging |

### Order workflow (reminder)

1. Waiter tablet **or** admin **Menu** places order → **Tablet orders** (or **Online orders**)
2. No charges at place time
3. Counter **Order booth**: enter service/delivery charges → **Print bill**
4. Order leaves Tablet/Online and appears under **All orders**

---

## Troubleshooting

| Symptom | Fix |
|---|---|
| App opens but “host offline” | Install Node; confirm `server\dist\index.js`; check `host-launch.log`; try `node server\dist\index.js` manually |
| Tablets can’t connect | Same Wi‑Fi; firewall TCP 3000 + UDP 41234; disable AP/client isolation; pair once via Settings QR |
| Tablet needs QR after every IP change | Host/app outdated — deploy latest `server/dist` + APK; confirm `/api/health` has `host_id` and `api_version` ≥ 4 |
| Print fails | Paths in Settings; printer powered; Test print; drivers / network reachability |
| Port already in use | Another TillSync/Node on 3000 — close it, or reboot counter PC |
| Delete/cancel weird errors after update | Fully quit app, replace `server\dist`, restart so host is not an old process |

---

## Minimal site kit

1. Node.js LTS installer  
2. Zip of Windows `Release\` + `server\` (`dist` + `node_modules`)  
3. Waiter APK  
4. This guide  
5. Default login: **Admin** / **1234** (change immediately)
