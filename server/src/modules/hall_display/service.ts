import { randomBytes, randomInt } from 'node:crypto';
import { devices } from '../../core/db/devices';
import { db } from '../../core/db/connection';
import { settings } from '../../core/db/index';
import { getCurrentLicense } from '../../core/license/licenseService';
import { displayPairingCodes, displaySessions } from './db';

const CODE_TTL_MS = 10 * 60 * 1000;

export type DisplayQueueItem = {
  display_no: number;
  order_type: string;
  /** Customer / guest name (orders.note). Never includes prices or product lines. */
  customer_name: string | null;
  table_number: string | null;
  ready_at?: string | null;
};

export type DisplayQueue = {
  restaurant_name: string;
  message: string;
  show_minutes: number;
  preparing: DisplayQueueItem[];
  ready: DisplayQueueItem[];
};

function todayKey(d = new Date()): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

export function createDisplayPairingCode(): {
  code: string;
  expires_at: string;
  qr_payload: string;
} {
  // One active unused code at a time keeps the admin UI simple.
  db.prepare(
    `DELETE FROM display_pairing_codes WHERE consumed_at IS NULL OR expires_at < ?`,
  ).run(new Date().toISOString());

  let code = '';
  for (let i = 0; i < 8; i++) {
    const candidate = String(randomInt(100000, 1000000));
    if (!displayPairingCodes.get(candidate)) {
      code = candidate;
      break;
    }
  }
  if (!code) throw new Error('Could not allocate pairing code');

  const expiresAt = new Date(Date.now() + CODE_TTL_MS).toISOString();
  displayPairingCodes.insert(code, expiresAt);
  return {
    code,
    expires_at: expiresAt,
    qr_payload: `tillsync-display:${code}`,
  };
}

export function pairDisplay(input: {
  code: string;
  deviceId: string;
  name?: string | null;
}):
  | { ok: true; token: string; device_id: string }
  | { ok: false; error: string; status: number } {
  const code = input.code.trim();
  if (!/^\d{6}$/.test(code)) {
    return { ok: false, error: 'Invalid pairing code', status: 400 };
  }
  const row = displayPairingCodes.get(code);
  if (!row || row.consumed_at) {
    return { ok: false, error: 'Pairing code not found or already used', status: 400 };
  }
  if (row.expires_at < new Date().toISOString()) {
    return { ok: false, error: 'Pairing code expired', status: 400 };
  }

  const maxDevices = getCurrentLicense()?.max_devices ?? 1;
  const existingSession = displaySessions.getByDevice(input.deviceId);
  if (existingSession && existingSession.revoked === 0) {
    // Re-pair same device: rotate token after consuming code.
    if (!displayPairingCodes.consume(code)) {
      return { ok: false, error: 'Pairing code expired or used', status: 400 };
    }
    displaySessions.revokeByDevice(input.deviceId);
    const token = randomBytes(32).toString('hex');
    displaySessions.insert(token, input.deviceId);
    devices.touch({
      deviceId: input.deviceId,
      app: 'display',
      name: input.name ?? 'Hall display',
      maxDevices,
    });
    return { ok: true, token, device_id: input.deviceId };
  }

  const touch = devices.touch({
    deviceId: input.deviceId,
    app: 'display',
    name: input.name ?? 'Hall display',
    maxDevices,
  });
  if (!touch.ok) {
    return {
      ok: false,
      error: touch.code === 'DEVICE_LIMIT' ? 'Device limit reached' : 'Device revoked',
      status: touch.code === 'DEVICE_LIMIT' ? 403 : 403,
    };
  }

  if (!displayPairingCodes.consume(code)) {
    return { ok: false, error: 'Pairing code expired or used', status: 400 };
  }

  displaySessions.revokeByDevice(input.deviceId);
  const token = randomBytes(32).toString('hex');
  displaySessions.insert(token, input.deviceId);
  return { ok: true, token, device_id: input.deviceId };
}

export function requireDisplayToken(
  token: string | undefined,
): { ok: true; deviceId: string } | { ok: false; error: string } {
  const raw = (token ?? '').trim();
  if (!raw) return { ok: false, error: 'Missing display token' };
  const session = displaySessions.getByToken(raw);
  if (!session || session.revoked === 1) {
    return { ok: false, error: 'Invalid or revoked display token' };
  }
  const device = devices.getById(session.device_id);
  if (!device || device.revoked === 1 || device.app !== 'display') {
    return { ok: false, error: 'Display device revoked' };
  }
  return { ok: true, deviceId: session.device_id };
}

export function getDisplayQueue(): DisplayQueue {
  const cfg = settings.get();
  const showMinutes = cfg.hall_display_show_minutes;
  const cutoff = new Date(Date.now() - showMinutes * 60_000).toISOString();
  // Include yesterday so late-night tickets still show after midnight
  // (same idea as kitchen's open-ticket window).
  const fromDay = (() => {
    const d = new Date();
    d.setDate(d.getDate() - 1);
    return todayKey(d);
  })();

  const rows = db
    .prepare(
      `SELECT display_no, order_type, kitchen_status, kitchen_ready_at, note, table_number
       FROM orders
       WHERE status != 'cancelled'
         AND (day_key IS NULL OR day_key >= ?)
         AND display_no IS NOT NULL
         AND COALESCE(kitchen_status, 'queued') IN ('preparing', 'ready')
       ORDER BY
         CASE WHEN kitchen_status = 'ready' THEN 0 ELSE 1 END,
         COALESCE(kitchen_ready_at, created_at) DESC`,
    )
    .all(fromDay) as Array<{
    display_no: number;
    order_type: string;
    kitchen_status: string;
    kitchen_ready_at: string | null;
    note: string | null;
    table_number: string | null;
  }>;

  const preparing: DisplayQueueItem[] = [];
  const ready: DisplayQueueItem[] = [];

  for (const row of rows) {
    const customerName = row.note?.trim() ? row.note.trim() : null;
    const tableNumber = row.table_number?.trim() ? row.table_number.trim() : null;
    if (row.kitchen_status === 'preparing') {
      preparing.push({
        display_no: row.display_no,
        order_type: row.order_type || 'dine_in',
        customer_name: customerName,
        table_number: tableNumber,
      });
    } else if (row.kitchen_status === 'ready') {
      if (row.kitchen_ready_at && row.kitchen_ready_at < cutoff) continue;
      ready.push({
        display_no: row.display_no,
        order_type: row.order_type || 'dine_in',
        customer_name: customerName,
        table_number: tableNumber,
        ready_at: row.kitchen_ready_at,
      });
    }
  }

  return {
    restaurant_name: cfg.restaurant_name,
    message: cfg.hall_display_message,
    show_minutes: showMinutes,
    preparing,
    ready,
  };
}

export function revokeDisplayForDevice(deviceId: string): void {
  displaySessions.revokeByDevice(deviceId);
}
