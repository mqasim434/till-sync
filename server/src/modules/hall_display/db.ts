import type Database from 'better-sqlite3';
import { db } from '../../core/db/connection';

export function migrateHallDisplayDb(_db: Database.Database): void {
  _db.exec(`
    CREATE TABLE IF NOT EXISTS display_pairing_codes (
      code TEXT PRIMARY KEY,
      expires_at TEXT NOT NULL,
      created_at TEXT NOT NULL,
      consumed_at TEXT
    );
    CREATE TABLE IF NOT EXISTS display_sessions (
      token TEXT PRIMARY KEY,
      device_id TEXT NOT NULL UNIQUE,
      created_at TEXT NOT NULL,
      revoked INTEGER NOT NULL DEFAULT 0
    );
    CREATE INDEX IF NOT EXISTS idx_display_sessions_device ON display_sessions(device_id);
  `);
}

export type DisplayPairingCodeRow = {
  code: string;
  expires_at: string;
  created_at: string;
  consumed_at: string | null;
};

export type DisplaySessionRow = {
  token: string;
  device_id: string;
  created_at: string;
  revoked: number;
};

export const displayPairingCodes = {
  insert(code: string, expiresAt: string): DisplayPairingCodeRow {
    const now = new Date().toISOString();
    db.prepare(
      `INSERT INTO display_pairing_codes (code, expires_at, created_at, consumed_at)
       VALUES (?, ?, ?, NULL)`,
    ).run(code, expiresAt, now);
    return {
      code,
      expires_at: expiresAt,
      created_at: now,
      consumed_at: null,
    };
  },

  get(code: string): DisplayPairingCodeRow | undefined {
    return db
      .prepare('SELECT * FROM display_pairing_codes WHERE code = ?')
      .get(code) as DisplayPairingCodeRow | undefined;
  },

  consume(code: string): boolean {
    const now = new Date().toISOString();
    const result = db
      .prepare(
        `UPDATE display_pairing_codes
         SET consumed_at = ?
         WHERE code = ? AND consumed_at IS NULL AND expires_at >= ?`,
      )
      .run(now, code, now);
    return result.changes > 0;
  },
};

export const displaySessions = {
  insert(token: string, deviceId: string): DisplaySessionRow {
    const now = new Date().toISOString();
    db.prepare(
      `INSERT INTO display_sessions (token, device_id, created_at, revoked)
       VALUES (?, ?, ?, 0)`,
    ).run(token, deviceId, now);
    return { token, device_id: deviceId, created_at: now, revoked: 0 };
  },

  getByToken(token: string): DisplaySessionRow | undefined {
    return db
      .prepare('SELECT * FROM display_sessions WHERE token = ?')
      .get(token) as DisplaySessionRow | undefined;
  },

  getByDevice(deviceId: string): DisplaySessionRow | undefined {
    return db
      .prepare('SELECT * FROM display_sessions WHERE device_id = ?')
      .get(deviceId) as DisplaySessionRow | undefined;
  },

  revokeByDevice(deviceId: string): void {
    db.prepare(
      `UPDATE display_sessions SET revoked = 1 WHERE device_id = ?`,
    ).run(deviceId);
  },

  revokeByToken(token: string): boolean {
    const result = db
      .prepare(`UPDATE display_sessions SET revoked = 1 WHERE token = ? AND revoked = 0`)
      .run(token);
    return result.changes > 0;
  },
};
