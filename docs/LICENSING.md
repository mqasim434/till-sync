# TillSync licensing

Licenses are signed JSON files verified **only on the host** with an embedded Ed25519 public key. Apps never hold the private key.

## Format

See `docs/TILLSYNC_MODULAR_REFACTOR.md` §3. Required fields include `license_id`, `client_id`, `modules`, `max_devices`, `branding`, and `signature`.

Rules:

- Canonical JSON = keys sorted at every level, no whitespace, UTF-8.
- `valid_until: null` = perpetual. If set and passed → **support expired** banner (POS still works).
- `trial: true` + expired `valid_until` → **trial expired** (block new orders).
- No license / bad signature → **unlicensed** (`core` only).

## Key material

| File | Where it lives |
|---|---|
| Private key (`*.pem`) | **Outside the repo** (e.g. `~/.tillsync/license_private.pem`). Back it up offline. |
| Public key | Embedded in `server/src/core/license/publicKey.ts` (shipped with every host). |

Never commit private keys or signed `*.license.json` client files (`.gitignore` already blocks `*.pem` and `*.license.json`).

## Commands (repo root)

```bash
npm install   # root tools (tsx)

# Generate a new key pair (prints public PEM to paste into publicKey.ts)
npx tsx tools/license/keygen.ts --out "$HOME/.tillsync/license_private.pem"

# Sign an unsigned template
npx tsx tools/license/sign.ts \
  --in tools/license/samples/dev-template.json \
  --key "$HOME/.tillsync/license_private.pem" \
  --out "$HOME/demo-restaurant.license.json"

# Verify against the embedded public key
npx tsx tools/license/verify.ts --in "$HOME/demo-restaurant.license.json"
```

Windows PowerShell: use `$env:USERPROFILE\.tillsync\license_private.pem`.

After `keygen`, replace the PEM string in `server/src/core/license/publicKey.ts` before shipping hosts that must accept licenses signed with the new private key.

## Activating on a venue

1. Counter Settings → **License and modules** → **Import license file**, or
2. Place `license.json` next to the SQLite DB (`server/data/license.json` / packaged `host/data/license.json`) and restart the host.

Client packaging (`tools/build/build.ts --license …`) can pre-install the file under `host/data/`.

## Device limits

Each tablet/TV that registers counts toward `max_devices`. Revoke unused devices in Settings. Hall displays use `app=display` and still count as devices once paired.
