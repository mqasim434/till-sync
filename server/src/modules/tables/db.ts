import { randomUUID } from 'node:crypto';
import type Database from 'better-sqlite3';
import type { DiningTable, DiningTableView, FloorPlan, Hall } from '../../types';
import { db, getExisting } from '../../core/db/connection';

export function migrateTablesDb(_db: Database.Database): void {
  _db.exec(`
    CREATE TABLE IF NOT EXISTS halls (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL UNIQUE,
      sort_order INTEGER NOT NULL DEFAULT 0,
      active INTEGER NOT NULL DEFAULT 1,
      created_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS dining_tables (
      id TEXT PRIMARY KEY,
      hall_id TEXT NOT NULL REFERENCES halls(id) ON DELETE CASCADE,
      name TEXT NOT NULL,
      sort_order INTEGER NOT NULL DEFAULT 0,
      active INTEGER NOT NULL DEFAULT 1,
      created_at TEXT NOT NULL,
      UNIQUE(hall_id, name)
    );
    CREATE INDEX IF NOT EXISTS idx_dining_tables_hall_id ON dining_tables(hall_id);
  `);
}

export const halls = {
  list(): Hall[] {
    return db.prepare('SELECT * FROM halls ORDER BY sort_order, name').all() as Hall[];
  },

  getById(id: string): Hall | undefined {
    return getExisting<Hall>('halls', id);
  },

  getByName(name: string): Hall | undefined {
    return db.prepare('SELECT * FROM halls WHERE lower(name) = lower(?)').get(name) as Hall | undefined;
  },

  insert(name: string): Hall {
    const max = db.prepare('SELECT COALESCE(MAX(sort_order), -1) as m FROM halls').get() as { m: number };
    const row: Hall = {
      id: randomUUID(),
      name,
      sort_order: max.m + 1,
      active: 1,
      created_at: new Date().toISOString(),
    };
    db.prepare(
      `INSERT INTO halls (id, name, sort_order, active, created_at) VALUES (@id, @name, @sort_order, @active, @created_at)`,
    ).run(row);
    return row;
  },

  update(id: string, patch: { name?: string; active?: boolean }): Hall | undefined {
    const existing = halls.getById(id);
    if (!existing) return undefined;
    const name = patch.name?.trim() || existing.name;
    const active = patch.active === undefined ? existing.active : patch.active ? 1 : 0;
    db.prepare('UPDATE halls SET name = ?, active = ? WHERE id = ?').run(name, active, id);
    return halls.getById(id);
  },

  remove(id: string): boolean {
    const existing = halls.getById(id);
    if (!existing) return false;
    db.prepare('DELETE FROM dining_tables WHERE hall_id = ?').run(id);
    db.prepare('DELETE FROM halls WHERE id = ?').run(id);
    return true;
  },
};

export const diningTables = {
  list(): DiningTable[] {
    return db
      .prepare('SELECT * FROM dining_tables ORDER BY hall_id, sort_order, name')
      .all() as DiningTable[];
  },

  getById(id: string): DiningTable | undefined {
    return getExisting<DiningTable>('dining_tables', id);
  },

  getByHallAndName(hallId: string, name: string): DiningTable | undefined {
    return db
      .prepare('SELECT * FROM dining_tables WHERE hall_id = ? AND lower(name) = lower(?)')
      .get(hallId, name) as DiningTable | undefined;
  },

  insert(hallId: string, name: string): DiningTable {
    if (!halls.getById(hallId)) throw new Error('Hall not found');
    const max = db
      .prepare('SELECT COALESCE(MAX(sort_order), -1) as m FROM dining_tables WHERE hall_id = ?')
      .get(hallId) as { m: number };
    const row: DiningTable = {
      id: randomUUID(),
      hall_id: hallId,
      name,
      sort_order: max.m + 1,
      active: 1,
      created_at: new Date().toISOString(),
    };
    db.prepare(
      `INSERT INTO dining_tables (id, hall_id, name, sort_order, active, created_at)
       VALUES (@id, @hall_id, @name, @sort_order, @active, @created_at)`,
    ).run(row);
    return row;
  },

  update(id: string, patch: { name?: string; active?: boolean; hall_id?: string }): DiningTable | undefined {
    const existing = diningTables.getById(id);
    if (!existing) return undefined;
    const hallId = patch.hall_id ?? existing.hall_id;
    if (!halls.getById(hallId)) throw new Error('Hall not found');
    const name = patch.name?.trim() || existing.name;
    const active = patch.active === undefined ? existing.active : patch.active ? 1 : 0;
    db.prepare('UPDATE dining_tables SET hall_id = ?, name = ?, active = ? WHERE id = ?').run(
      hallId,
      name,
      active,
      id,
    );
    return diningTables.getById(id);
  },

  remove(id: string): boolean {
    const existing = diningTables.getById(id);
    if (!existing) return false;
    db.prepare('DELETE FROM dining_tables WHERE id = ?').run(id);
    return true;
  },

  occupiedMap(): Map<string, string> {
    const rows = db
      .prepare(
        `SELECT id, table_id, table_number FROM orders
         WHERE status != 'cancelled'
           AND printed_at IS NULL
           AND COALESCE(order_type, 'dine_in') = 'dine_in'
           AND (
             (table_id IS NOT NULL AND table_id != '')
             OR (table_number IS NOT NULL AND table_number != '')
           )`,
      )
      .all() as Array<{ id: string; table_id: string | null; table_number: string | null }>;
    const map = new Map<string, string>();
    for (const row of rows) {
      if (row.table_id) map.set(row.table_id, row.id);
    }
    // Fallback match by label when older orders lack table_id.
    const allTables = diningTables.list();
    for (const row of rows) {
      if (row.table_id || !row.table_number) continue;
      const label = row.table_number.replace(/^T/i, '').trim().toLowerCase();
      const match = allTables.find((t) => t.name.toLowerCase() === label);
      if (match && !map.has(match.id)) map.set(match.id, row.id);
    }
    return map;
  },

  /** Clear table assignment from the open order occupying this table. */
  release(tableId: string): { released: boolean; order_id: string | null } {
    const occupied = diningTables.occupiedMap();
    const orderId = occupied.get(tableId) ?? null;
    if (!orderId) return { released: false, order_id: null };
    db.prepare(
      `UPDATE orders SET table_id = NULL, table_number = NULL
       WHERE id = ? AND status != 'cancelled' AND printed_at IS NULL`,
    ).run(orderId);
    return { released: true, order_id: orderId };
  },

  listWithStatus(): DiningTableView[] {
    const occupied = diningTables.occupiedMap();
    const hallNames = new Map(halls.list().map((h) => [h.id, h.name]));
    return diningTables.list().map((t) => ({
      ...t,
      hall_name: hallNames.get(t.hall_id),
      occupied: occupied.has(t.id),
      occupied_by_order_id: occupied.get(t.id) ?? null,
    }));
  },
};

export function getFloorPlan(): FloorPlan {
  return {
    halls: halls.list(),
    tables: diningTables.listWithStatus(),
  };
}
