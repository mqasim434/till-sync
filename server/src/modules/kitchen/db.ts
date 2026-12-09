import type Database from 'better-sqlite3';
import { columnExists } from '../../core/db/connection';
import type { KitchenStatus } from '../../types';

const STATUSES: KitchenStatus[] = ['queued', 'preparing', 'ready', 'served'];

export function migrateKitchenDb(_db: Database.Database): void {
  if (!columnExists('orders', 'kitchen_status')) {
    _db.exec(
      `ALTER TABLE orders ADD COLUMN kitchen_status TEXT NOT NULL DEFAULT 'queued'`,
    );
  }
  if (!columnExists('orders', 'kitchen_started_at')) {
    _db.exec(`ALTER TABLE orders ADD COLUMN kitchen_started_at TEXT`);
  }
  if (!columnExists('orders', 'kitchen_ready_at')) {
    _db.exec(`ALTER TABLE orders ADD COLUMN kitchen_ready_at TEXT`);
  }
  if (!columnExists('orders', 'kitchen_served_at')) {
    _db.exec(`ALTER TABLE orders ADD COLUMN kitchen_served_at TEXT`);
  }
  if (!columnExists('categories', 'station')) {
    _db.exec(`ALTER TABLE categories ADD COLUMN station TEXT`);
  }
  _db.exec(
    `CREATE INDEX IF NOT EXISTS idx_orders_kitchen_status ON orders(kitchen_status)`,
  );
  _db.exec(`CREATE INDEX IF NOT EXISTS idx_orders_day_key ON orders(day_key)`);
}

export function isKitchenStatus(value: string): value is KitchenStatus {
  return (STATUSES as string[]).includes(value);
}

/** Forward one step or back one step undo. */
export function nextKitchenStatus(
  current: KitchenStatus,
  target: KitchenStatus,
): KitchenStatus | null {
  const i = STATUSES.indexOf(current);
  const j = STATUSES.indexOf(target);
  if (i < 0 || j < 0) return null;
  if (j === i + 1 || j === i - 1) return target;
  return null;
}
