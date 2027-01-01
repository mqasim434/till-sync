# Client packaging (`tools/build`)

Builds a client delivery folder from a signed license (or a generic pack).

```bash
# From repo root (Windows for the counter + host bundle)
npm install
npx tsx tools/build/build.ts --license path/to/client.license.json
npx tsx tools/build/build.ts --generic --version 1.0.0
npx tsx tools/build/build.ts --license … --brand-name "Demo Cafe" --brand-icon ./icon.png
```

Flags:

| Flag | Meaning |
|---|---|
| `--license` | Verify signature, install `host/data/license.json`, build only licensed Android apps |
| `--generic` | All apps; activate later in Settings |
| `--out` | Output directory (default `dist/<client_id>`) |
| `--version` | Override root `VERSION` |
| `--brand-name` / `--brand-icon` | Counter window title + Android labels/icons |
| `--skip-windows` / `--skip-android` | CI matrix splits |
| `--skip-call-helper` | Leave out phone calls, which need the .NET 10 and Windows 11 SDKs to build |

Pinned portable Node: see `BUNDLED_NODE_VERSION` in `constants.ts` (downloaded into `tools/build/.cache/`).

GitHub: **Actions → Build client pack** (`.github/workflows/build-client.yml`). Pass a base64 license or set `generic: true`. The private signing key must never be stored in the workflow.
