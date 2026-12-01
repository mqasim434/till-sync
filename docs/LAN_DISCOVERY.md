# TillSync LAN Discovery (UDP + host ID)

This document explains **why** mobile clients can find the counter PC after an IP change, and **how** TillSync implements that — especially the UDP broadcast path.

---

## The problem

TillSync is an **offline LAN POS**:

- One **Windows counter PC** runs the Node host (`http://<lan-ip>:3000`).
- **Waiter tablets** talk to that host over Wi‑Fi (REST + WebSocket).

DHCP often changes the counter PC’s IP (`192.168.1.20` → `192.168.1.47`).  
If tablets only stored the old IP, they would stay offline until someone rescanned a QR code.

So the design goal is:

> Pair once to a **stable venue identity**, then **rediscover the current IP** automatically on the LAN.

---

## Core idea: identity ≠ address

| Concept | What it is | Changes when IP changes? |
|---|---|---|
| **IP:port** | Network address (`192.168.1.20:3000`) | Yes |
| **`host_id`** | UUID saved in host SQLite settings | No (generated once) |

Flow:

1. First pair (QR / Find host / manual IP) → tablet saves `host_id` + last `hostBaseUrl`.
2. Later, if health/WebSocket fails → tablet asks the LAN “who is TillSync?”.
3. Host replies with its **current** `lan_ip` + same `host_id`.
4. Tablet updates saved IP and reconnects — **no QR**.

QR remains the last resort when the network blocks discovery.

---

## Discovery stack (layered)

TillSync does **not** rely on UDP alone. Client discovery order:

```
1) Probe last saved IP  →  GET /api/health  (verify host_id)
2) UDP broadcast        →  ask LAN, match host_id
3) mDNS / Bonjour       →  browse tillsync-host, verify host_id
4) localhost            →  desktop admin on same PC only
```

If all fail → UI shows Scan QR / enter IP.

UDP is the **primary rediscovery** path because many restaurant routers break multicast (mDNS) but still allow subnet broadcast.

---

## Theory: UDP broadcast discovery

### Why UDP?

- **No prior IP needed** — tablet can shout to the whole subnet.
- **Lightweight** — one short request, one short reply.
- Works on many home/SMB Wi‑Fi networks where mDNS is flaky.

### Broadcast vs unicast

- **Unicast**: send to one known IP (needs address already).
- **Broadcast**: send to `255.255.255.255` (or `x.x.x.255`) so every device on the subnet can hear it.

The tablet does not know the host IP, so it broadcasts a magic string.  
Only the TillSync host understands that magic and replies **unicast** back to the tablet’s address/port.

```
Tablet                         LAN                          Host PC
  |                             |                              |
  |--- UDP "TILLSYNC_DISCOVER" -->|--- broadcast -------------->|
  |                             |                              |
  |                             |   (only TillSync replies)    |
  |<-- UDP JSON { lan_ip, ... }-|<--------- unicast -----------|
  |                             |                              |
  |--- HTTP GET /api/health --->|                              |
  |<-- { ok, host_id, ... } ----|                              |
```

### Why verify with HTTP after UDP?

UDP replies can be forged on a LAN. TillSync always:

1. Takes `lan_ip` + `port` from the UDP JSON.
2. Calls `GET http://<lan_ip>:<port>/api/health`.
3. Accepts only if `ok: true` and `host_id` matches the paired venue (when known).

So UDP finds candidates; **health is the trust check**.

---

## Protocol details

### Ports

| Protocol | Port | Purpose |
|---|---|---|
| HTTP / WebSocket | **TCP 3000** | API + live sync |
| Discovery | **UDP 41234** | “Who is the host?” |

Windows Firewall must allow **both** on Private networks.

### Request (tablet → LAN)

- Transport: UDP
- Destination: `255.255.255.255:41234` and each local iface’s `*.*.*.255:41234`
- Payload (UTF-8 text):

```text
TILLSYNC_DISCOVER
```

### Reply (host → tablet)

Unicast UDP JSON:

```json
{
  "service": "tillsync-host",
  "host_id": "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx",
  "port": 3000,
  "lan_ip": "192.168.1.47",
  "api_version": 4
}
```

---

## Implementation map

### Server (Node host)

**File:** [`server/src/services/discoveryService.ts`](../server/src/services/discoveryService.ts)

On host start ([`server/src/index.ts`](../server/src/index.ts)):

1. `settings.ensureHostId()` — load or create UUID in SQLite `settings` table (`host_id`).
2. `startDiscovery({ httpPort, hostId, apiVersion, locationName })`:
   - Publishes **mDNS** as `tillsync-host` with TXT `host_id`.
   - Binds **UDP 41234**, listens for `TILLSYNC_DISCOVER`, replies with JSON above.

**Health** ([`server/src/routes/index.ts`](../server/src/routes/index.ts)):

```http
GET /api/health
→ { ok, service, api_version, host_id, ... }
```

**Pairing QR** ([`server/src/routes/settings.ts`](../server/src/routes/settings.ts)):

```text
tillsync://pair?host_id=...&ip=...&port=3000
```

Legacy `ip:port` still works on the client.

### Client (Flutter tablet / desktop)

**File:** [`packages/tillsync_core/lib/data/api/discovery_service.dart`](../packages/tillsync_core/lib/data/api/discovery_service.dart)

- `discover(lastBaseUrl:, expectedHostId:)` — layered discovery.
- `_udpDiscover()`:
  - `RawDatagramSocket.bind(...)`
  - `broadcastEnabled = true`
  - send magic to `255.255.255.255` + subnet broadcasts
  - parse JSON replies, filter by `host_id` when paired
  - probe `/api/health` before accepting

**Persistence:** [`packages/tillsync_core/lib/data/prefs/app_prefs.dart`](../packages/tillsync_core/lib/data/prefs/app_prefs.dart)

- `host_base_url` — last known HTTP base
- `host_id` — stable venue id

**Silent reconnect:** [`packages/tillsync_core/lib/data/sync/sync_engine.dart`](../packages/tillsync_core/lib/data/sync/sync_engine.dart) + [`packages/tillsync_core/lib/providers.dart`](../packages/tillsync_core/lib/providers.dart)

When health fails or WebSocket stays down:

1. Call rediscovery with saved `hostId`.
2. Update API base URL + WebSocket URL.
3. Persist new IP via `setHostEndpoint`.
4. Reconnect without logging the waiter out.

---

## First pair vs later reconnect

### First pair

1. Waiter scans QR (or Find host / types IP).
2. Client hits `/api/health`, stores `host_id` + URL.
3. Login works as usual.

### Later (IP changed)

1. Saved IP fails health / WS.
2. UDP broadcast finds host with same `host_id`.
3. Tablet saves new `http://<new-ip>:3000`.
4. Sync resumes (short “Connecting…”).

### Multiple TillSync hosts on one Wi‑Fi

Only the host whose `host_id` matches the tablet’s saved id is accepted.  
Wrong venue / neighbor PC cannot steal the tablet silently.

---

## What can still block discovery

These are **network** limits, not app bugs:

- **AP / client isolation** (guest Wi‑Fi) — tablets cannot see the PC at all.
- Firewall missing **UDP 41234** inbound on the host.
- Different VLANs / SSIDs.
- Corporate networks that drop broadcast.

Then QR / manual IP is required. Prefer:

- Same SSID for PC + tablets  
- Isolation off  
- DHCP reservation / static IP on the counter PC (belt-and-suspenders)

See also [`DEPLOY.md`](../DEPLOY.md) firewall rules.

---

## Quick mental model

```
host_id  = “which restaurant host am I paired to?”
UDP      = “where is that host on the LAN right now?”
health   = “prove it, then use TCP 3000 for real traffic”
QR       = “human fallback when the LAN won’t help”
```

That is the theory and the implementation of TillSync’s automatic LAN IP fetch for mobile clients.
