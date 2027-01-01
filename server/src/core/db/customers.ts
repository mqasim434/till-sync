import { randomUUID } from 'node:crypto';
import type { CallLogView, CallOutcome, Customer } from '../../types';
import { db } from './connection';

/**
 * Comparison key for a phone number, so "+92 300 1234567", "0092300…",
 * "0300-1234567" and "3001234567" are the same customer.
 *
 * Pakistani numbers lose their country code / trunk zero. Numbers from other
 * countries keep every digit. Returns null when there is nothing to match on
 * (withheld caller id).
 */
export function phoneKey(raw: string | null | undefined): string | null {
  const text = (raw ?? '').trim();
  let digits = text.replace(/\D/g, '');
  const international = text.startsWith('+') || digits.startsWith('00');
  if (digits.startsWith('00')) digits = digits.slice(2);
  if (digits.startsWith('92') && (international || digits.length === 12)) {
    digits = digits.slice(2);
    if (digits.startsWith('0')) digits = digits.slice(1);
  } else if (!international && digits.startsWith('0')) {
    digits = digits.slice(1);
  }
  return digits.length > 0 ? digits : null;
}

export function migrateCustomersDb(): void {
  db.exec(`
    CREATE TABLE IF NOT EXISTS customers (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      phone TEXT NOT NULL,
      phone_key TEXT NOT NULL UNIQUE,
      notes TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_customers_name ON customers(name COLLATE NOCASE);

    CREATE TABLE IF NOT EXISTS call_logs (
      id TEXT PRIMARY KEY,
      phone TEXT,
      phone_key TEXT,
      outcome TEXT NOT NULL,
      started_at TEXT NOT NULL,
      answered_at TEXT,
      ended_at TEXT NOT NULL,
      handled_by_user_id TEXT
    );
    CREATE INDEX IF NOT EXISTS idx_call_logs_started_at ON call_logs(started_at);
    CREATE INDEX IF NOT EXISTS idx_call_logs_phone_key ON call_logs(phone_key);
  `);
}

export class CustomerPhoneTakenError extends Error {
  constructor(name: string) {
    super(`That number is already saved as ${name}`);
  }
}

export const customers = {
  list(query?: string): Customer[] {
    const q = query?.trim();
    if (!q) {
      return db
        .prepare('SELECT * FROM customers ORDER BY name COLLATE NOCASE, created_at')
        .all() as Customer[];
    }
    const like = (s: string) => `%${s.replace(/[\\%_]/g, '\\$&')}%`;
    // Only search by number when the text looks like one, not for "Table 2".
    const key = /^[\d\s+()-]+$/.test(q) ? phoneKey(q) : null;
    return db
      .prepare(
        `SELECT * FROM customers
         WHERE name LIKE @name ESCAPE '\\' OR (@key IS NOT NULL AND phone_key LIKE @key ESCAPE '\\')
         ORDER BY name COLLATE NOCASE, created_at`,
      )
      .all({ name: like(q), key: key ? like(key) : null }) as Customer[];
  },

  getById(id: string): Customer | undefined {
    return db.prepare('SELECT * FROM customers WHERE id = ?').get(id) as Customer | undefined;
  },

  findByPhone(phone: string): Customer | undefined {
    const key = phoneKey(phone);
    if (!key) return undefined;
    return db.prepare('SELECT * FROM customers WHERE phone_key = ?').get(key) as
      | Customer
      | undefined;
  },

  /** Without an id this is "save this caller": an existing number is renamed. */
  save(input: { id?: string; name: string; phone: string; notes?: string | null }): Customer {
    const key = phoneKey(input.phone);
    if (!key) throw new Error('Phone number is required');
    const now = new Date().toISOString();
    const holder = customers.findByPhone(input.phone);
    if (input.id && holder && holder.id !== input.id) {
      throw new CustomerPhoneTakenError(holder.name);
    }
    const existing = input.id ? customers.getById(input.id) : holder;
    const row: Customer = {
      id: existing?.id ?? input.id ?? randomUUID(),
      name: input.name.trim(),
      phone: input.phone.trim(),
      phone_key: key,
      notes: input.notes === undefined ? (existing?.notes ?? null) : input.notes?.trim() || null,
      created_at: existing?.created_at ?? now,
      updated_at: now,
    };
    db.prepare(
      `INSERT INTO customers (id, name, phone, phone_key, notes, created_at, updated_at)
       VALUES (@id, @name, @phone, @phone_key, @notes, @created_at, @updated_at)
       ON CONFLICT(id) DO UPDATE SET
         name = excluded.name, phone = excluded.phone, phone_key = excluded.phone_key,
         notes = excluded.notes, updated_at = excluded.updated_at`,
    ).run(row);
    return row;
  },

  remove(id: string): boolean {
    return db.prepare('DELETE FROM customers WHERE id = ?').run(id).changes > 0;
  },
};

export const callLogs = {
  /** Idempotent on id, so the counter can safely retry after a host restart. */
  insert(input: {
    id: string;
    phone?: string | null;
    outcome: CallOutcome;
    started_at: string;
    answered_at?: string | null;
    ended_at: string;
    handled_by_user_id: string;
  }): void {
    const phone = input.phone?.trim() || null;
    db.prepare(
      `INSERT INTO call_logs
         (id, phone, phone_key, outcome, started_at, answered_at, ended_at, handled_by_user_id)
       VALUES
         (@id, @phone, @phone_key, @outcome, @started_at, @answered_at, @ended_at, @handled_by_user_id)
       ON CONFLICT(id) DO NOTHING`,
    ).run({
      id: input.id,
      phone,
      phone_key: phoneKey(phone),
      outcome: input.outcome,
      started_at: input.started_at,
      answered_at: input.answered_at ?? null,
      ended_at: input.ended_at,
      handled_by_user_id: input.handled_by_user_id,
    });
  },

  list(limit: number): CallLogView[] {
    return db
      .prepare(
        `SELECT l.id, l.phone, l.outcome, l.started_at, l.answered_at, l.ended_at,
                c.id AS customer_id, c.name AS customer_name
         FROM call_logs l
         LEFT JOIN customers c ON c.phone_key = l.phone_key
         ORDER BY l.started_at DESC
         LIMIT ?`,
      )
      .all(limit) as CallLogView[];
  },
};
