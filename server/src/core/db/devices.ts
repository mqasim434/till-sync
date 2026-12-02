import { db } from './connection';

export type DeviceApp = 'counter' | 'waiter' | 'kitchen' | 'display';

export type DeviceRow = {
  device_id: string;
  app: DeviceApp;
  name: string | null;
  user_id: string | null;
  first_seen: string;
  last_seen: string;
  revoked: number;
};

export function migrateDevicesDb(): void {
  db.exec(`
    CREATE TABLE IF NOT EXISTS devices (
      device_id TEXT PRIMARY KEY,
      app TEXT NOT NULL,
      name TEXT,
      user_id TEXT,
      first_seen TEXT NOT NULL,
      last_seen TEXT NOT NULL,
      revoked INTEGER NOT NULL DEFAULT 0
    );
    CREATE INDEX IF NOT EXISTS idx_devices_revoked ON devices(revoked);
  `);
}

export const devices = {
  list(): DeviceRow[] {
    return db
      .prepare('SELECT * FROM devices ORDER BY last_seen DESC')
      .all() as DeviceRow[];
  },

  getById(deviceId: string): DeviceRow | undefined {
    return db.prepare('SELECT * FROM devices WHERE device_id = ?').get(deviceId) as
      | DeviceRow
      | undefined;
  },

  countActive(): number {
    const row = db.prepare('SELECT COUNT(*) AS c FROM devices WHERE revoked = 0').get() as {
      c: number;
    };
    return row.c;
  },

  /**
   * Register or touch a device. Returns error code when over limit on first sight.
   */
  touch(input: {
    deviceId: string;
    app: DeviceApp;
    name?: string | null;
    userId?: string | null;
    maxDevices: number;
  }): { ok: true; device: DeviceRow } | { ok: false; code: 'DEVICE_LIMIT' | 'REVOKED' } {
    const now = new Date().toISOString();
    const existing = devices.getById(input.deviceId);
    if (existing) {
      if (existing.revoked === 1) return { ok: false, code: 'REVOKED' };
      db.prepare(
        `UPDATE devices SET app = ?, name = COALESCE(?, name), user_id = COALESCE(?, user_id), last_seen = ?
         WHERE device_id = ?`,
      ).run(input.app, input.name ?? null, input.userId ?? null, now, input.deviceId);
      return { ok: true, device: devices.getById(input.deviceId)! };
    }

    const active = devices.countActive();
    if (active >= input.maxDevices) {
      return { ok: false, code: 'DEVICE_LIMIT' };
    }

    db.prepare(
      `INSERT INTO devices (device_id, app, name, user_id, first_seen, last_seen, revoked)
       VALUES (?, ?, ?, ?, ?, ?, 0)`,
    ).run(input.deviceId, input.app, input.name ?? null, input.userId ?? null, now, now);
    return { ok: true, device: devices.getById(input.deviceId)! };
  },

  revoke(deviceId: string): boolean {
    const existing = devices.getById(deviceId);
    if (!existing || existing.revoked === 1) return false;
    db.prepare('UPDATE devices SET revoked = 1, last_seen = ? WHERE device_id = ?').run(
      new Date().toISOString(),
      deviceId,
    );
    return true;
  },
};
