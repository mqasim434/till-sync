# TillSync — Deployment

Offline LAN POS. One **counter Windows PC** runs the admin app + bundled Node host. Waiter, kitchen, and hall display clients pair over the LAN (Android and/or Windows) and **never** run the Node host.

```
[Waiter / Kitchen / Hall]  -- REST + WebSocket --  [LAN]  --  [Counter + host]
```

---

## Roles

| Device | Install | Role |
|---|---|---|
| Counter Windows PC | Counter zip (`counter-windows.zip`) | Source of truth, printing, admin UI, license |
| Waiter Android tablet | Waiter APK | Place / follow-up orders |
| Kitchen Android / Windows | Kitchen APK or `kitchen-windows.zip` | KDS tickets |
| Hall display Android TV / Windows | Hall APK or `hall_display-windows.zip` | Customer preparing/ready numbers |

Satellite apps must **never** run the Node host.

---

## Preferred: license pack (`tools/build`)

On a Windows build machine (or GitHub **Build client pack** workflow):

```bash
npm install
npx tsx tools/build/build.ts --license path/to/client.license.json
# or every app, activate later:
npx tsx tools/build/build.ts --generic
```

Output under `dist/<client_id>/`:

- `counter-windows.zip` — exe + `host/` (Node portable + `dist` + `node_modules` + optional `data/license.json`)
- `waiter-*.apk` / zips if licensed
- `kitchen-*.apk` / `kitchen-windows.zip` if licensed
- `hall_display-*.apk` / `hall_display-windows.zip` if licensed
- `README.txt`

See `tools/build/README.md` and `docs/LICENSING.md`.

---

## Manual kit (development)

### Host

```bash
cd server && npm install && npm run build
```

### Counter

```bash
dart pub get
cd apps/admin && flutter build windows --release
```

Copy `apps/admin/build/windows/x64/runner/Release/` and place a `host/` (or `server/`) folder beside the exe with `dist/`, production `node_modules/`, and preferably `host/node/node.exe` from the build script.

### APKs

```bash
cd apps/waiter && flutter build apk --release
cd apps/kitchen && flutter build apk --release
cd apps/hall_display && flutter build apk --release
```

---

## Counter install

1. Unzip `counter-windows.zip` (e.g. `C:\TillSync\`).
2. Allow firewall **TCP 3000** and **UDP 41234** on Private networks.
3. Same Wi‑Fi as tablets (no guest/client isolation). Prefer a DHCP reservation for the PC.
4. Run the exe — host starts from `host/` with bundled Node (no system Node required for packaged builds).
5. Sign in **Admin** / **1234**, then change the PIN.
6. Import license in **Settings → License and modules** if the pack was `--generic`.

Health: `http://127.0.0.1:3000/api/health` should show `ok`, `version`, `api_version`, and `modules`.

---

## Waiter / kitchen tablets

1. Install the APK.
2. Scan the pairing QR from counter **Settings → Network** (or enter IP).
3. Sign in with a waiter or kitchen PIN.
4. Module must be on the license; otherwise the app shows a license gate.

---

## Hall display (Android TV)

1. Sideload the hall display APK (`adb install` or USB).
2. Pair the host (discovery / IP) like other LAN apps.
3. On the counter: **Settings → Devices → Pair hall display** → note the 6-digit code / QR.
4. On the TV enter the code (D-pad friendly). No staff PIN.
5. Marking an order **ready** on the kitchen tablet should show its number under **Ready to collect** within about a second.

Revoke a display from the Devices list if a box is replaced.

---

## Backups and updates

- Host snapshots SQLite under `host/data` backups (or `server/backups` in dev) every 15 minutes.
- To update: replace the counter Release files and `host/dist` (+ `node_modules` if dependencies changed); keep `host/data` (DB + `license.json`).
- Bump product version in root `VERSION` before packaging.

---

## Troubleshooting

| Symptom | Check |
|---|---|
| Tablets cannot find host | Same LAN, firewall, router isolation, `/api/health` from tablet browser |
| “License outdated” / host restart loop | Rebuild `host/dist`, match `API_VERSION` |
| Hall display blank | Module `hall_display` licensed; display paired; kitchen advancing to preparing/ready |
| No Node on PC | Packaged build must include `host/node/node.exe` |
