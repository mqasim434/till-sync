# TillSync license samples

Unsigned template: `dev-template.json`.

## Commands (from repo root)

Uses the server's `zod` dependency (run with a Node that can resolve `server/node_modules`).

```bash
# Create a new Ed25519 key pair (private key stays outside the repo)
npx tsx tools/license/keygen.ts --out "$HOME/.tillsync/license_private.pem"

# Sign a client license
npx tsx tools/license/sign.ts \
  --in tools/license/samples/dev-template.json \
  --key "$HOME/.tillsync/license_private.pem" \
  --out "$HOME/client.license.json"

# Verify a signed license against the embedded server public key
npx tsx tools/license/verify.ts --in "$HOME/client.license.json"
```

On Windows PowerShell, use `$env:USERPROFILE\.tillsync\license_private.pem`.

After `keygen`, paste the printed public key into `server/src/core/license/publicKey.ts` before shipping a host build.

Never commit `*.pem` or signed `*.license.json` (except files under this samples folder if they are unsigned templates).
