# TillSync Control — internal dashboard (Cursor build plan)

**Audience:** Cursor Agent chats. One phase per chat. Do not start the next phase until the current one builds and its checks pass.

**Product:** Internal-only ops console for *you* (Author Software / TillSync). Not customer-facing. Used to manage venues, issue signed licenses, trigger client packs, and download artifacts.

**Relationship to the POS repo (`till-sync`):**
- POS host verifies licenses with the **embedded public key**.
- Control holds the **private key** (Supabase secret) and produces the same JSON shape as `tools/license` + `server/src/core/license/schema.ts`.
- Control triggers `.github/workflows/build-client.yml` (workflow_dispatch) with a **already-signed** license (base64) or `generic: true`.
- Never put the private key in the POS repo, the browser, or GitHub Actions inputs as a signing key.

---

## Stack decision (locked)

| Layer | Choice | Why |
|---|---|---|
| UI | **React 19 + Vite + TypeScript** | Fast internal SPA, excellent Cursor support |
| Routing | **React Router 7** | Simple admin routes |
| Data / Auth / Storage | **Supabase** (Postgres + Auth + Storage + Edge Functions) | Relational clients/licenses/builds; RLS; secrets for signing; file storage for `.license.json` and zip/APK artifacts |
| Styling | **Tailwind CSS v4 + shadcn/ui** | Fast, consistent admin UI without a design detour |
| Validation | **Zod** | Share license shape with POS |
| Server logic | **Supabase Edge Functions (Deno)** | Sign licenses, dispatch GitHub builds, webhook ingest — private key never reaches the browser |
| Tests | **Vitest** (unit) + **Playwright** (smoke, Phase 6+) | Modular, no E2E tax until core works |
| Hosting | **Vercel** or **Netlify** for the SPA; Supabase cloud for backend | SPA + managed backend |

**Not Firebase for this product:** Firestore is a poor fit for relational “client → many licenses → many builds”, joins, and audit queries. Supabase Auth + Postgres + Storage covers the same ground with less glue.

**Out of scope for v1:** customer self-serve portal, payments, public marketing site, phone-home telemetry from venues.

---

## 1. Repo layout

Create a **new private repo** (recommended): `tillsync-control`  
(Do not fold this into the POS monorepo — different deploy, different secrets, different threat model.)

```
tillsync-control/
  package.json                 workspace root (npm)
  apps/
    web/                       Vite React SPA
  packages/
    shared/                    Zod schemas, module catalog, types (no secrets)
  supabase/
    config.toml
    migrations/                SQL migrations (numbered)
    seed.sql                   Optional demo client
    functions/
      sign-license/            Ed25519 sign → upload JSON → return license row
      trigger-build/           GitHub Actions workflow_dispatch
      github-webhook/          Optional: build status → builds table
  docs/
    ARCHITECTURE.md            Short overview (optional; this file can live here too)
  .env.example
  README.md
```

Copy the **module catalog** and **license body schema** from POS (`docs/MODULES.md`, `server/src/core/license/schema.ts`) into `packages/shared` and keep them in sync manually (add a comment “must match till-sync”).

---

## 2. Domain model

### Entities

| Entity | Purpose |
|---|---|
| `profiles` | Admin users (1:1 with `auth.users`) |
| `clients` | Venues / buyers (`client_id` stable slug) |
| `licenses` | Issued signed licenses (immutable after sign; revoke = new row + flag) |
| `builds` | Packaging jobs linked to a license or generic |
| `artifacts` | Storage paths for zip/apk outputs |
| `audit_events` | Who did what (sign, trigger build, download, revoke) |

### Module ids (must match POS)

`core`, `waiter`, `tables`, `kitchen`, `hall_display`, `inventory`, `staff`, `expenses`, `reports`  
Reserved (show disabled): `rider`, `online_ordering`, `tax_pra`, `tax_fbr`, `tax_zatca`  
Dependency rule (same as POS): selecting `hall_display` implies `kitchen` (+ `core` always).

### License JSON (output contract)

Must verify with POS `tools/license/verify.ts` / host `verifyLicenseObject`:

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
  "modules": ["core", "waiter", "tables", "kitchen"],
  "branding": {
    "name": "Demo Restaurant",
    "phone": "0300 0000000",
    "address": "Main Bazaar",
    "accent": "#F2A541"
  },
  "signature": "<base64 Ed25519>"
}
```

Canonicalisation: keys sorted at every level, no whitespace, UTF-8 — same algorithm as POS `canonical.ts` (`crypto.sign(null, data, key)`).

---

## 3. Database (Supabase Postgres)

### Migration sketch

```sql
-- profiles
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  display_name text,
  role text not null default 'admin' check (role in ('admin', 'viewer')),
  created_at timestamptz not null default now()
);

-- clients
create table public.clients (
  id uuid primary key default gen_random_uuid(),
  client_id text not null unique,          -- slug used in license JSON
  business_name text not null,
  contact_name text,
  contact_phone text,
  contact_email text,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid references public.profiles(id)
);

-- licenses (append-only signed payloads)
create table public.licenses (
  id uuid primary key default gen_random_uuid(),
  client_uuid uuid not null references public.clients(id) on delete restrict,
  license_id text not null unique,         -- e.g. TS-0007
  plan text not null default 'offline_lan',
  max_devices int not null check (max_devices > 0),
  modules text[] not null,
  trial boolean not null default false,
  valid_until timestamptz,                 -- null = perpetual
  branding jsonb not null,
  issued_at timestamptz not null,
  payload jsonb not null,                  -- full signed license object
  storage_path text,                       -- licenses/{client_id}/{license_id}.license.json
  revoked_at timestamptz,
  revoke_reason text,
  created_at timestamptz not null default now(),
  created_by uuid references public.profiles(id)
);

-- builds
create type public.build_kind as enum ('licensed', 'generic');
create type public.build_status as enum (
  'queued', 'dispatched', 'running', 'succeeded', 'failed', 'cancelled'
);

create table public.builds (
  id uuid primary key default gen_random_uuid(),
  client_uuid uuid references public.clients(id),
  license_id uuid references public.licenses(id),
  kind public.build_kind not null,
  status public.build_status not null default 'queued',
  version text,                            -- product VERSION override
  brand_name text,
  github_run_id bigint,
  github_run_url text,
  error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid references public.profiles(id)
);

create table public.artifacts (
  id uuid primary key default gen_random_uuid(),
  build_id uuid not null references public.builds(id) on delete cascade,
  label text not null,                     -- counter-windows | waiter | kitchen | hall_display
  content_type text,
  storage_path text not null,
  size_bytes bigint,
  created_at timestamptz not null default now()
);

create table public.audit_events (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references public.profiles(id),
  action text not null,
  entity_type text not null,
  entity_id uuid,
  meta jsonb not null default '{}',
  created_at timestamptz not null default now()
);
```

### RLS

- Enable RLS on all tables.
- `authenticated` users with `profiles.role in ('admin','viewer')` can **read**.
- Only `admin` can **insert/update** clients, sign licenses, trigger builds, revoke.
- `viewer` is read-only (optional; can ship admin-only in Phase 1 and add viewer in Phase 5).
- Service role used only inside Edge Functions.

### Storage buckets

| Bucket | Access | Contents |
|---|---|---|
| `licenses` | private | `{client_id}/{license_id}.license.json` |
| `builds` | private | `{build_id}/counter-windows.zip`, APKs, README |

Signed download URLs via Edge Function or short-lived Supabase signed URLs (admin only).

---

## 4. Edge Functions

### Secrets (Supabase project secrets)

| Secret | Purpose |
|---|---|
| `LICENSE_PRIVATE_KEY_PEM` | Ed25519 PKCS8 PEM (never log) |
| `GITHUB_TOKEN` | PAT or GitHub App token with `actions:write` on `mqasim434/till-sync` |
| `GITHUB_REPO` | e.g. `mqasim434/till-sync` |
| `GITHUB_WORKFLOW_FILE` | `build-client.yml` |
| `GITHUB_REF` | e.g. `platform` or `main` |
| `WEBHOOK_SECRET` | Optional GitHub webhook HMAC |

### `sign-license`

Input (JSON): `client_uuid`, `modules[]`, `max_devices`, `trial`, `valid_until`, `plan`, `branding`, optional `license_id`.  
Steps:
1. Auth: require JWT + admin role.
2. Load client; allocate next `license_id` (`TS-` + padded sequence) if omitted.
3. Expand modules (always include `core`; if `hall_display` → add `kitchen`).
4. Build unsigned body; canonicalise; sign with private key.
5. Insert `licenses` row; upload JSON to Storage; write `audit_events`.
6. Return license row + download path.

Unit-test canonical + sign against a fixture public key in Vitest (Deno tests or shared package tests with `@noble/ed25519` / Node crypto in `packages/shared` if you extract crypto to a portable module). Prefer implementing canonical + verify in `packages/shared` with a Node-compatible API and calling the same code from the Edge Function via duplicated minimal Deno port **or** keep signing only in Edge Function and test with `supabase functions serve` + integration tests.

**Pragmatic Phase 2 approach:** put `canonical.ts` + `sign.ts` logic in `packages/shared` using Web Crypto / `@noble/ed25519` so Vitest can run in Node; Edge Function imports the same algorithm (copy or bundle).

### `trigger-build`

Input: `license_uuid` **or** `{ generic: true, client_uuid? }`, optional `version`, `brand_name`.  
Steps:
1. Auth admin.
2. Insert `builds` row `status=queued`.
3. If licensed: read payload from DB; base64 the JSON string.
4. `POST https://api.github.com/repos/{repo}/actions/workflows/{file}/dispatches` with inputs matching POS workflow (`license_b64` / `generic` / `version` / `brand_name`).
5. Set status `dispatched`; audit log.
6. Return build id.

### Artifact ingest (choose one in Phase 4)

**A (simpler for v1):** After CI finishes, operator downloads GitHub Actions artifacts and uploads via Control UI (“Attach artifacts”).  
**B (better):** GitHub Actions final job uploads to Supabase Storage with a service key, or Control polls GitHub Artifacts API and mirrors into Storage.

Ship **A** in Phase 4; leave **B** as Phase 4b optional.

---

## 5. Web app screens (internal)

Auth gate: email/password (Supabase Auth). Invite-only (disable public signups).

| Route | Screen | Notes |
|---|---|---|
| `/login` | Login | |
| `/` | Dashboard | Counts: clients, active licenses, builds running/failed |
| `/clients` | Client list | Search by name / client_id |
| `/clients/new` | Create client | |
| `/clients/:id` | Client detail | Tabs: Overview, Licenses, Builds, Notes |
| `/clients/:id/licenses/new` | Issue license | Module checklist, devices, trial, branding defaults from client |
| `/licenses/:id` | License detail | JSON preview, download, revoke, “Build pack” |
| `/builds` | Build list | Status filters |
| `/builds/:id` | Build detail | Trigger meta, attach/download artifacts |
| `/settings` | Settings | Module catalog (read-only), your profile, link to POS VERSION note |

**UX rules:** dense admin, not marketing. Prefer tables + forms. Confirm destructive actions (revoke). Show module dependency hints when toggling `hall_display`.

---

## 6. Shared package responsibilities

`packages/shared`:

- `MODULE_CATALOG` (id, name, dependsOn, reserved)
- `expandModules(selected: string[]): string[]`
- `licenseBodySchema` (Zod) — unsigned and signed variants
- `canonicalise(obj): string` + `licensePayloadBytes`
- Helpers: `nextLicenseIdSuggestion`, slugify `client_id`

No React, no Supabase client, no secrets — pure TS, fully unit-tested.

---

## 7. Testing strategy

| Layer | Tool | What |
|---|---|---|
| Shared | Vitest | canonical, expandModules, zod parse, sign/verify round-trip with ephemeral keypair |
| SQL | `supabase db reset` + pgTAP or manual migration smoke | RLS policies with two roles |
| Edge | `supabase functions serve` + curl/Vitest HTTP | sign + dispatch mocked GitHub |
| Web | Vitest + Testing Library | module picker, forms |
| Smoke | Playwright | login → create client → issue license (against local Supabase) |

CI on Control repo: `npm test` + `npm run typecheck` + `npm run build`.

---

## 8. Environment

`.env.example` (web):

```
VITE_SUPABASE_URL=
VITE_SUPABASE_ANON_KEY=
```

Never put `LICENSE_PRIVATE_KEY_PEM` or `GITHUB_TOKEN` in Vite env.

Local: Supabase CLI (`supabase start`). Seed one admin user via dashboard or seed script.

---

## 9. Phased build (one Cursor chat each)

### Phase 0 — You (manual)

1. Create private GitHub repo `tillsync-control`.
2. Create Supabase project.
3. Generate or reuse Ed25519 key pair; put **private** PEM in Supabase secrets; ensure POS `publicKey.ts` matches the **public** key.
4. Create GitHub PAT (fine-scoped) for workflow dispatch; store as Supabase secret.
5. Disable public signups in Supabase Auth; create your admin user.

---

### Phase 1 — Scaffold + auth shell

```
Read docs/TILLSYNC_CONTROL_DASHBOARD.md. Do Phase 1 only.

Create the tillsync-control monorepo layout (apps/web, packages/shared, supabase/).
Vite React TS + Tailwind + shadcn + React Router.
Supabase client wrapper.
Login page + auth-gated app shell (sidebar: Dashboard, Clients, Builds, Settings).
Invite-only: no public register route.
packages/shared: MODULE_CATALOG + expandModules + zod stubs + vitest.
README with local supabase start + npm run dev.
Acceptance: npm test (shared), npm run build (web), login against local Supabase works.
```

---

### Phase 2 — Schema + clients CRUD

```
Read docs/TILLSYNC_CONTROL_DASHBOARD.md. Do Phase 2 only.

Add supabase/migrations for profiles, clients, licenses, builds, artifacts, audit_events + RLS.
Trigger: on auth user create → profiles row (admin).
Clients list/create/detail (notes, contact fields).
Audit log write on client create/update.
Seed SQL optional.
Acceptance: migration applies cleanly; admin can CRUD clients; anon/unauthenticated blocked by RLS; vitest for expandModules still green.
```

---

### Phase 3 — License signing

```
Read docs/TILLSYNC_CONTROL_DASHBOARD.md. Do Phase 3 only.

Implement packages/shared canonicalise + sign/verify (noble/ed25519 or webcrypto) with tests matching POS rules.
Edge Function sign-license: admin-only, expand modules, persist licenses + Storage upload + audit.
UI: Issue license form on client; license detail with download of .license.json.
Acceptance: signed file verifies with POS verify.ts / same public key; revoked flag works; private key never in browser bundle (grep build output).
```

---

### Phase 4 — Builds + artifacts

```
Read docs/TILLSYNC_CONTROL_DASHBOARD.md. Do Phase 4 only.

Edge Function trigger-build → GitHub workflow_dispatch (inputs aligned with till-sync build-client.yml).
Builds list/detail UI; status dispatched.
Manual artifact upload UI into Storage (path builds/{id}/...) + artifacts rows (Approach A).
Download via signed URL.
Acceptance: dispatch succeeds against a test workflow or mocked fetch in tests; artifact upload/download works for admin.
```

---

### Phase 5 — Dashboard polish + viewer role + hardening

```
Read docs/TILLSYNC_CONTROL_DASHBOARD.md. Do Phase 5 only.

Dashboard counts and recent activity.
Viewer role RLS (read-only).
Settings page: show module catalog, warn if hall_display without kitchen in UI.
Rate-limit notes / confirm dialogs for revoke and rebuild.
Error toasts; empty states.
Playwright smoke: login → client → license (local).
Acceptance: flutter/POS not touched; Control typecheck + tests + build pass; README documents secrets and “how to issue a pack”.
```

---

### Phase 6 (optional) — GitHub webhook + auto artifact mirror

```
Read docs/TILLSYNC_CONTROL_DASHBOARD.md. Do Phase 6 only (optional).

github-webhook Edge Function: update builds.status from workflow_run events.
Optional job in till-sync workflow OR Control poller to mirror Actions artifacts into Supabase Storage.
Acceptance: build row flips to succeeded/failed without manual refresh; artifacts appear automatically when configured.
```

---

## 10. Security checklist (every phase)

- [ ] Private key only in Edge Function secrets
- [ ] No service role key in the SPA
- [ ] RLS enabled; tested with anon key
- [ ] Audit events for sign / revoke / dispatch / download
- [ ] Storage buckets private
- [ ] CORS locked to Control web origin in production
- [ ] GitHub token least privilege (`actions:write` on one repo)

---

## 11. Acceptance for “v1 done”

You can, alone, without CLI:

1. Log into Control.
2. Create a client.
3. Issue a signed license with selected modules.
4. Download `.license.json` that the POS host accepts.
5. Trigger a licensed (or generic) GitHub client build.
6. Attach or fetch artifacts and download the counter zip / APKs.
7. See an audit trail of those actions.

---

## 12. Handoff notes for Cursor

- Prefer small PRs / commits per phase.
- Do not modify `till-sync` POS code unless Phase 6 explicitly needs a workflow tweak — and then only `.github/workflows/build-client.yml`.
- Keep UI modular: `features/clients`, `features/licenses`, `features/builds`, `features/auth`.
- Colocate tests with packages; mock Supabase in unit tests; use real local Supabase for smoke.
- When unsure about license bytes, treat POS `server/src/core/license/*` as source of truth.

---

## 13. Suggested first prompt (paste into a new Cursor Agent on empty `tillsync-control` repo)

```
Read the file docs/TILLSYNC_CONTROL_DASHBOARD.md (copy it into this repo first if needed).
Do Phase 1 only: scaffold React+Vite+Supabase Control app, shared package, auth shell, tests.
Do not implement license signing or GitHub builds yet.
```
