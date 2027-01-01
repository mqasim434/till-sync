import { randomUUID } from 'node:crypto';
import bcrypt from 'bcrypt';
import fs from 'node:fs';
import path from 'node:path';
import type {
  AttendanceDay,
  AttendanceDayView,
  Category,
  DiningTable,
  DiningTableView,
  Employee,
  EmployeePublic,
  Expense,
  ExpenseCategory,
  ExpenseView,
  FloorPlan,
  Hall,
  HostSettings,
  Ingredient,
  IngredientMovement,
  IngredientUnit,
  Order,
  OrderItem,
  OrderItemView,
  OrderWithItems,
  Product,
  PublicUser,
  Recipe,
  RecipeLine,
  RecipeLineView,
  RecipeView,
  SalarySlip,
  SalarySlipView,
  StockMovement,
  User,
  UserRole,
} from '../../types';
import {
  columnExists,
  db,
  getDbPath,
  getExisting,
  hasForeignKey,
  withTransaction,
} from './connection';
export { db, getDbPath, withTransaction } from './connection';
import { migrateExpensesDb } from '../../modules/expenses/db';
import { migrateHallDisplayDb } from '../../modules/hall_display/db';
import { migrateInventoryDb } from '../../modules/inventory/db';
import { migrateKitchenDb } from '../../modules/kitchen/db';
import { migrateStaffDb } from '../../modules/staff/db';
import { migrateTablesDb } from '../../modules/tables/db';
import { migrateCustomersDb } from './customers';
import { migrateDevicesDb } from './devices';
export { callLogs, customers } from './customers';
export { devices } from './devices';


const SCHEMA_VERSION = 2;

function migrate(): void {
  db.exec(`
    CREATE TABLE IF NOT EXISTS schema_version (
      version INTEGER PRIMARY KEY
    );
  `);

  const row = db.prepare('SELECT version FROM schema_version LIMIT 1').get() as
    | { version: number }
    | undefined;

  if (row && row.version >= SCHEMA_VERSION) return;

  if (row && row.version < SCHEMA_VERSION) {
    db.exec(`
      PRAGMA foreign_keys = OFF;
      DROP TABLE IF EXISTS order_items;
      DROP TABLE IF EXISTS stock_movements;
      DROP TABLE IF EXISTS orders;
      DROP TABLE IF EXISTS products;
      DROP TABLE IF EXISTS devices;
      DROP TABLE IF EXISTS users;
      DROP TABLE IF EXISTS settings;
      PRAGMA foreign_keys = ON;
    `);
  }

  const schemaSql = fs.readFileSync(path.join(__dirname, 'schema.sql'), 'utf8');
  db.exec(schemaSql);

  if (!row) {
    db.prepare('INSERT INTO schema_version (version) VALUES (?)').run(SCHEMA_VERSION);
  } else {
    db.prepare('UPDATE schema_version SET version = ?').run(SCHEMA_VERSION);
  }
}

function ensureColumns(): void {
  if (!columnExists('products', 'track_qty')) {
    db.exec(`ALTER TABLE products ADD COLUMN track_qty INTEGER NOT NULL DEFAULT 1`);
  }
  if (!columnExists('products', 'variants')) {
    db.exec(`ALTER TABLE products ADD COLUMN variants TEXT`);
  }
  if (!columnExists('order_items', 'variant_name')) {
    db.exec(`ALTER TABLE order_items ADD COLUMN variant_name TEXT`);
  }
  if (!columnExists('products', 'deleted')) {
    db.exec(`ALTER TABLE products ADD COLUMN deleted INTEGER NOT NULL DEFAULT 0`);
  }
  db.exec(`
    CREATE TABLE IF NOT EXISTS categories (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL UNIQUE,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL
    )
  `);
  if (!columnExists('orders', 'source')) {
    db.exec(`ALTER TABLE orders ADD COLUMN source TEXT NOT NULL DEFAULT 'tablet'`);
  }
  if (!columnExists('orders', 'day_key')) {
    db.exec(`ALTER TABLE orders ADD COLUMN day_key TEXT`);
  }
  if (!columnExists('orders', 'display_no')) {
    db.exec(`ALTER TABLE orders ADD COLUMN display_no INTEGER`);
  }
  if (!columnExists('orders', 'service_charge_cents')) {
    db.exec(`ALTER TABLE orders ADD COLUMN service_charge_cents INTEGER NOT NULL DEFAULT 0`);
  }
  if (!columnExists('orders', 'order_type')) {
    db.exec(`ALTER TABLE orders ADD COLUMN order_type TEXT NOT NULL DEFAULT 'dine_in'`);
  }
  if (!columnExists('orders', 'table_id')) {
    db.exec(`ALTER TABLE orders ADD COLUMN table_id TEXT`);
  }
  if (!columnExists('users', 'allowed_modules')) {
    db.exec(`ALTER TABLE users ADD COLUMN allowed_modules TEXT`);
  }
  dropStaffProductForeignKeys();
  // Must run AFTER FK rebuild — that rebuild used to drop these columns.
  ensurePaymentColumns();
  backfillDisplayNumbers();
  ensurePerfIndexes();
}

function ensurePerfIndexes(): void {
  db.exec(`CREATE INDEX IF NOT EXISTS idx_orders_day_key ON orders(day_key)`);
  db.exec(`CREATE INDEX IF NOT EXISTS idx_orders_kitchen_status ON orders(kitchen_status)`);
  db.exec(`CREATE INDEX IF NOT EXISTS idx_orders_table_id ON orders(table_id)`);
  db.exec(`CREATE INDEX IF NOT EXISTS idx_orders_created_at ON orders(created_at)`);
  db.exec(`CREATE INDEX IF NOT EXISTS idx_orders_status ON orders(status)`);
  db.exec(`CREATE INDEX IF NOT EXISTS idx_order_items_order_id ON order_items(order_id)`);
  db.exec(`CREATE INDEX IF NOT EXISTS idx_order_items_product_id ON order_items(product_id)`);
}

function ensurePaymentColumns(): void {
  if (!columnExists('orders', 'paid_at')) {
    db.exec(`ALTER TABLE orders ADD COLUMN paid_at TEXT`);
  }
  if (!columnExists('orders', 'payment_status')) {
    db.exec(`ALTER TABLE orders ADD COLUMN payment_status TEXT NOT NULL DEFAULT 'unpaid'`);
    // Preserve historical sales: bills already printed count as paid.
    db.exec(`
      UPDATE orders
      SET payment_status = 'paid',
          paid_at = COALESCE(printed_at, created_at)
      WHERE status != 'cancelled'
        AND printed_at IS NOT NULL
    `);
  }
}

function dropStaffProductForeignKeys(): void {
  const ordersFk = hasForeignKey('orders', 'placed_by_user_id') || hasForeignKey('orders', 'cancelled_by_user_id');
  const itemsFk = hasForeignKey('order_items', 'product_id');
  if (!ordersFk && !itemsFk) return;

  db.pragma('foreign_keys = OFF');
  const tx = db.transaction(() => {
    if (ordersFk) {
      const hasPayment = columnExists('orders', 'payment_status');
      const hasPaidAt = columnExists('orders', 'paid_at');
      const hasTableId = columnExists('orders', 'table_id');
      const hasService = columnExists('orders', 'service_charge_cents');
      const hasOrderType = columnExists('orders', 'order_type');
      const hasSource = columnExists('orders', 'source');
      const hasDayKey = columnExists('orders', 'day_key');
      const hasDisplayNo = columnExists('orders', 'display_no');
      const paymentExpr = hasPayment
        ? `CASE
             WHEN LOWER(COALESCE(payment_status, '')) = 'paid' THEN 'paid'
             WHEN LOWER(COALESCE(payment_status, '')) = 'unpaid' THEN 'unpaid'
             WHEN status != 'cancelled' AND printed_at IS NOT NULL THEN 'paid'
             ELSE 'unpaid'
           END`
        : `CASE
             WHEN status != 'cancelled' AND printed_at IS NOT NULL THEN 'paid'
             ELSE 'unpaid'
           END`;
      const paidAtExpr = hasPaidAt
        ? `COALESCE(paid_at, CASE WHEN printed_at IS NOT NULL THEN printed_at ELSE NULL END)`
        : `CASE WHEN printed_at IS NOT NULL THEN printed_at ELSE NULL END`;
      const tableIdExpr = hasTableId ? 'table_id' : 'NULL';
      const serviceExpr = hasService ? 'COALESCE(service_charge_cents, 0)' : '0';
      const orderTypeExpr = hasOrderType ? `COALESCE(order_type, 'dine_in')` : `'dine_in'`;
      const sourceExpr = hasSource ? `COALESCE(source, 'tablet')` : `'tablet'`;
      const dayKeyExpr = hasDayKey ? 'day_key' : 'NULL';
      const displayNoExpr = hasDisplayNo ? 'display_no' : 'NULL';
      db.exec(`
        CREATE TABLE orders_new (
          id TEXT PRIMARY KEY,
          placed_by_user_id TEXT NOT NULL,
          table_number TEXT,
          table_id TEXT,
          status TEXT NOT NULL,
          total_cents INTEGER NOT NULL,
          service_charge_cents INTEGER NOT NULL DEFAULT 0,
          note TEXT,
          created_at TEXT NOT NULL,
          cancelled_at TEXT,
          cancelled_by_user_id TEXT,
          printed_at TEXT,
          synced_at TEXT,
          source TEXT NOT NULL DEFAULT 'tablet',
          order_type TEXT NOT NULL DEFAULT 'dine_in',
          payment_status TEXT NOT NULL DEFAULT 'unpaid',
          paid_at TEXT,
          day_key TEXT,
          display_no INTEGER
        );
        INSERT INTO orders_new (
          id, placed_by_user_id, table_number, table_id, status, total_cents, service_charge_cents, note,
          created_at, cancelled_at, cancelled_by_user_id, printed_at, synced_at, source, order_type,
          payment_status, paid_at, day_key, display_no
        )
        SELECT
          id, placed_by_user_id, table_number, ${tableIdExpr}, status, total_cents,
          ${serviceExpr}, note,
          created_at, cancelled_at, cancelled_by_user_id, printed_at, synced_at, ${sourceExpr},
          ${orderTypeExpr},
          ${paymentExpr},
          ${paidAtExpr},
          ${dayKeyExpr}, ${displayNoExpr}
        FROM orders;
        DROP TABLE orders;
        ALTER TABLE orders_new RENAME TO orders;
        CREATE INDEX IF NOT EXISTS idx_orders_created_at ON orders(created_at);
        CREATE INDEX IF NOT EXISTS idx_orders_status ON orders(status);
        CREATE INDEX IF NOT EXISTS idx_orders_day_key ON orders(day_key);
      `);
    }
    if (itemsFk) {
      const hasVariant = columnExists('order_items', 'variant_name');
      const variantSelect = hasVariant ? 'variant_name' : 'NULL';
      db.exec(`
        CREATE TABLE order_items_new (
          id TEXT PRIMARY KEY,
          order_id TEXT NOT NULL,
          product_id TEXT NOT NULL,
          qty INTEGER NOT NULL,
          unit_price_cents INTEGER NOT NULL,
          variant_name TEXT
        );
        INSERT INTO order_items_new (id, order_id, product_id, qty, unit_price_cents, variant_name)
        SELECT id, order_id, product_id, qty, unit_price_cents, ${variantSelect} FROM order_items;
        DROP TABLE order_items;
        ALTER TABLE order_items_new RENAME TO order_items;
        CREATE INDEX IF NOT EXISTS idx_order_items_order_id ON order_items(order_id);
      `);
    }
  });
  tx();
  db.pragma('foreign_keys = ON');
}

function localDayKey(iso?: string | null): string {
  const d = iso ? new Date(iso) : new Date();
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

export function formatOrderCode(displayNo?: number | null): string {
  if (!displayNo || displayNo < 1) return 'ODR-…';
  return `ODR-${String(displayNo).padStart(2, '0')}`;
}

function nextDisplayNo(dayKey: string): number {
  const row = db.prepare(`SELECT COALESCE(MAX(display_no), 0) AS m FROM orders WHERE day_key = ?`).get(dayKey) as {
    m: number;
  };
  return row.m + 1;
}

function backfillDisplayNumbers(): void {
  const missing = db
    .prepare(`SELECT id, created_at FROM orders WHERE display_no IS NULL OR day_key IS NULL ORDER BY created_at ASC`)
    .all() as Array<{ id: string; created_at: string }>;
  if (missing.length === 0) return;
  const update = db.prepare(`UPDATE orders SET day_key = ?, display_no = ? WHERE id = ?`);
  const counts = new Map<string, number>();
  const existing = db.prepare(`SELECT day_key, MAX(display_no) AS m FROM orders WHERE display_no IS NOT NULL GROUP BY day_key`).all() as Array<{
    day_key: string;
    m: number;
  }>;
  for (const row of existing) counts.set(row.day_key, row.m ?? 0);
  const tx = db.transaction(() => {
    for (const order of missing) {
      const dayKey = localDayKey(order.created_at);
      const next = (counts.get(dayKey) ?? 0) + 1;
      counts.set(dayKey, next);
      update.run(dayKey, next, order.id);
    }
  });
  tx();
}

function seedSettings(): void {
  const insert = db.prepare(
    `INSERT OR IGNORE INTO settings (key, value) VALUES (?, ?)`,
  );
  insert.run('restaurant_name', process.env.LOCATION_NAME ?? 'TillSync');
  insert.run('contact_phone', '');
  insert.run('address', '');
  insert.run('customer_printer', process.env.CUSTOMER_PRINTER ?? process.env.PRINTER_INTERFACE ?? '');
  insert.run('kitchen_printer', process.env.KITCHEN_PRINTER ?? process.env.PRINTER_INTERFACE ?? '');
  insert.run('tax_bps', '0');
  insert.run('currency', 'PKR');
  insert.run('service_charge_mode', 'manual');
  insert.run('service_charge_bps', '0');
  insert.run('kitchen_print_mode', 'when_no_kds');
  insert.run('kitchen_alert_minutes', '10');
  insert.run('hall_display_show_minutes', '10');
  insert.run('hall_display_message', 'Please collect your order when ready');
  db.prepare(`UPDATE settings SET value = '0' WHERE key = 'tax_bps' AND value = '800'`).run();
  // Retire old venue branding defaults.
  db.prepare(
    `UPDATE settings SET value = 'TillSync'
     WHERE key = 'restaurant_name'
       AND (
         value IN ('The Daily Grind', 'Jugnoo Sajji', 'Jugno Sajji', '')
         OR lower(value) LIKE '%jugno%'
       )`,
  ).run();
  db.prepare(
    `UPDATE settings SET value = ''
     WHERE key = 'address'
       AND (value IS NULL OR value = '' OR lower(value) LIKE '%jugno%')`,
  ).run();
}

function resolveBootstrapAdminPin(): string {
  if (process.env.ADMIN_PIN && process.env.ADMIN_PIN.trim()) {
    return process.env.ADMIN_PIN.trim();
  }
  // Production installs get a one-time random PIN (logged once on first boot).
  // Local/dev keeps the documented default for a predictable first login.
  if (process.env.NODE_ENV === 'production') {
    return String(Math.floor(100000 + Math.random() * 900000));
  }
  return '1234';
}

/** Creates the first Admin user when the users table is empty. Never resets an existing PIN. */
export function seedAdminIfEmpty(): string | null {
  const count = db.prepare('SELECT COUNT(*) as c FROM users').get() as { c: number };
  if (count.c === 0) {
    const pin = resolveBootstrapAdminPin();
    const now = new Date().toISOString();
    db.prepare(`
      INSERT INTO users (id, name, pin_hash, role, active, allowed_modules, created_at, updated_at)
      VALUES (@id, @name, @pin_hash, @role, 1, @allowed_modules, @created_at, @updated_at)
    `).run({
      id: randomUUID(),
      name: 'Admin',
      pin_hash: bcrypt.hashSync(pin, 10),
      role: 'admin',
      allowed_modules: null,
      created_at: now,
      updated_at: now,
    });
    db.prepare(`INSERT OR REPLACE INTO settings (key, value) VALUES ('default_admin_ready', '1')`).run();
    return pin;
  }

  // Legacy installs may lack the flag — mark ready without touching credentials.
  const ready = db.prepare(`SELECT value FROM settings WHERE key = 'default_admin_ready'`).get() as
    | { value: string }
    | undefined;
  if (!ready) {
    db.prepare(`INSERT OR REPLACE INTO settings (key, value) VALUES ('default_admin_ready', '1')`).run();
  }

  return null;
}

function runModuleMigrations(): void {
  migrateTablesDb(db);
  migrateInventoryDb(db);
  migrateStaffDb(db);
  migrateExpensesDb(db);
  migrateKitchenDb(db);
  migrateHallDisplayDb(db);
}

try {
  migrate();
  ensureColumns();
  runModuleMigrations();
  migrateDevicesDb();
  migrateCustomersDb();
  seedSettings();
} catch (err) {
  console.error('[db] startup migration failed — host cannot start safely:', err);
  throw err;
}


function toPublicUser(user: User): PublicUser {
  const { pin_hash: _hash, ...rest } = user;
  return rest;
}

export const users = {
  list(): PublicUser[] {
    const rows = db.prepare('SELECT * FROM users ORDER BY name').all() as User[];
    return rows.map(toPublicUser);
  },

  listWithHashes(): User[] {
    return db.prepare('SELECT * FROM users ORDER BY name').all() as User[];
  },

  getById(id: string): User | undefined {
    return getExisting<User>('users', id);
  },

  getByName(name: string): User | undefined {
    return db.prepare('SELECT * FROM users WHERE lower(name) = lower(?)').get(name) as User | undefined;
  },

  insert(input: {
    name: string;
    pin: string;
    role: UserRole;
    active?: number;
    allowed_modules?: string[] | null;
  }): PublicUser {
    const now = new Date().toISOString();
    const allowed =
      input.allowed_modules === undefined
        ? null
        : input.allowed_modules === null
          ? null
          : JSON.stringify(input.allowed_modules);
    const row: User = {
      id: randomUUID(),
      name: input.name,
      pin_hash: bcrypt.hashSync(input.pin, 10),
      role: input.role,
      active: input.active ?? 1,
      allowed_modules: allowed,
      created_at: now,
      updated_at: now,
    };
    db.prepare(`
      INSERT INTO users (id, name, pin_hash, role, active, allowed_modules, created_at, updated_at)
      VALUES (@id, @name, @pin_hash, @role, @active, @allowed_modules, @created_at, @updated_at)
    `).run(row);
    return toPublicUser(row);
  },

  update(
    id: string,
    patch: {
      name?: string;
      pin?: string;
      role?: UserRole;
      active?: number;
      allowed_modules?: string[] | null;
    },
  ): PublicUser | undefined {
    const existing = users.getById(id);
    if (!existing) return undefined;
    let allowed = existing.allowed_modules ?? null;
    if (patch.allowed_modules !== undefined) {
      allowed =
        patch.allowed_modules === null ? null : JSON.stringify(patch.allowed_modules);
    }
    const next: User = {
      ...existing,
      name: patch.name ?? existing.name,
      pin_hash: patch.pin ? bcrypt.hashSync(patch.pin, 10) : existing.pin_hash,
      role: patch.role ?? existing.role,
      active: patch.active ?? existing.active,
      allowed_modules: allowed,
      updated_at: new Date().toISOString(),
    };
    db.prepare(`
      UPDATE users
      SET name = @name, pin_hash = @pin_hash, role = @role, active = @active,
          allowed_modules = @allowed_modules, updated_at = @updated_at
      WHERE id = @id
    `).run(next);
    return toPublicUser(next);
  },
};

export const categories = {
  list(): Category[] {
    return db.prepare('SELECT * FROM categories ORDER BY sort_order, name').all() as Category[];
  },

  getById(id: string): Category | undefined {
    return getExisting<Category>('categories', id);
  },

  getByName(name: string): Category | undefined {
    return db
      .prepare('SELECT * FROM categories WHERE lower(name) = lower(?)')
      .get(name) as Category | undefined;
  },

  insert(name: string, station?: string | null): Category {
    const max = db.prepare('SELECT COALESCE(MAX(sort_order), -1) as m FROM categories').get() as { m: number };
    const row: Category = {
      id: randomUUID(),
      name,
      sort_order: max.m + 1,
      station: station?.trim() ? station.trim() : null,
      created_at: new Date().toISOString(),
    };
    db.prepare(
      `INSERT INTO categories (id, name, sort_order, station, created_at)
       VALUES (@id, @name, @sort_order, @station, @created_at)`,
    ).run(row);
    return row;
  },

  update(
    id: string,
    name: string,
    station?: string | null,
  ): Category | undefined {
    const existing = categories.getById(id);
    if (!existing) return undefined;
    const nextStation =
      station === undefined
        ? (existing.station ?? null)
        : station?.trim()
          ? station.trim()
          : null;
    db.prepare('UPDATE categories SET name = ?, station = ? WHERE id = ?').run(
      name,
      nextStation,
      id,
    );
    if (existing.name !== name) {
      db.prepare('UPDATE products SET category = ? WHERE category = ?').run(name, existing.name);
    }
    return categories.getById(id);
  },

  remove(id: string): boolean {
    const existing = categories.getById(id);
    if (!existing) return false;
    db.prepare('DELETE FROM categories WHERE id = ?').run(id);
    return true;
  },
};

export const products = {
  list(): Product[] {
    return db
      .prepare(
        `SELECT * FROM products WHERE deleted = 0
         ORDER BY category COLLATE NOCASE ASC, name COLLATE NOCASE ASC`,
      )
      .all() as Product[];
  },

  getById(id: string): Product | undefined {
    return getExisting<Product>('products', id);
  },

  upsert(product: Product): Product {
    const existing = getExisting<Product>('products', product.id);
    const row = {
      ...product,
      sku: existing?.sku ?? product.sku ?? null,
      deleted: 0,
    };
    if (existing) {
      db.prepare(`
        UPDATE products
        SET name = @name, sku = @sku, price_cents = @price_cents, stock_qty = @stock_qty,
            category = @category, description = @description, image_url = @image_url,
            available = @available, track_qty = @track_qty, variants = @variants,
            deleted = 0, updated_at = @updated_at
        WHERE id = @id
      `).run(row);
      return products.getById(product.id)!;
    }
    db.prepare(`
      INSERT INTO products (
        id, name, sku, price_cents, stock_qty, category, description, image_url,
        available, track_qty, variants, deleted, updated_at
      ) VALUES (
        @id, @name, @sku, @price_cents, @stock_qty, @category, @description, @image_url,
        @available, @track_qty, @variants, 0, @updated_at
      )
    `).run(row);
    return products.getById(product.id)!;
  },

  remove(id: string): boolean {
    const existing = getExisting<Product>('products', id);
    if (!existing || existing.deleted === 1) return false;
    db.prepare(`UPDATE products SET deleted = 1, available = 0, updated_at = ? WHERE id = ?`).run(
      new Date().toISOString(),
      id,
    );
    return true;
  },

  applyStockDelta(productId: string, delta: number): Product | undefined {
    const now = new Date().toISOString();
    // Never allow finished-good stock below zero (oversell clamps at 0).
    db.prepare(`
      UPDATE products
      SET stock_qty = MAX(0, stock_qty + @delta), updated_at = @now
      WHERE id = @id
    `).run({ id: productId, delta, now });
    return products.getById(productId);
  },

  setStockQty(productId: string, stockQty: number): Product | undefined {
    if (!Number.isFinite(stockQty) || stockQty < 0) return undefined;
    const now = new Date().toISOString();
    db.prepare(`
      UPDATE products
      SET stock_qty = @stock_qty, updated_at = @now
      WHERE id = @id AND deleted = 0
    `).run({ id: productId, stock_qty: Math.floor(stockQty), now });
    return products.getById(productId);
  },
};

export const orders = {
  getById(id: string): Order | undefined {
    return getExisting<Order>('orders', id);
  },

  insertIdempotent(order: Order): { row: Order; inserted: boolean } {
    const existing = getExisting<Order>('orders', order.id);
    if (existing) return { row: existing, inserted: false };
    // Guard against older DBs / FK rebuilds that dropped payment columns.
    ensurePaymentColumns();
    const dayKey = localDayKey(order.created_at);
    const displayNo = nextDisplayNo(dayKey);
    const row = { ...order, day_key: dayKey, display_no: displayNo };
    try {
    db.prepare(`
        INSERT INTO orders (
          id, placed_by_user_id, table_number, table_id, status, total_cents, service_charge_cents, note,
          created_at, cancelled_at, cancelled_by_user_id, printed_at, synced_at, source, order_type,
          payment_status, paid_at, day_key, display_no
        ) VALUES (
          @id, @placed_by_user_id, @table_number, @table_id, @status, @total_cents, @service_charge_cents, @note,
          @created_at, @cancelled_at, @cancelled_by_user_id, @printed_at, @synced_at, @source, @order_type,
          @payment_status, @paid_at, @day_key, @display_no
        )
      `).run({
        ...row,
        table_id: order.table_id ?? null,
        service_charge_cents: order.service_charge_cents ?? 0,
        order_type: order.order_type === 'takeaway' || order.order_type === 'delivery' ? order.order_type : 'dine_in',
        payment_status: order.payment_status === 'paid' ? 'paid' : 'unpaid',
        paid_at: order.paid_at ?? null,
      });
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error('[db] order insert failed:', message);
      throw new Error(
        message.includes('no such column')
          ? 'Host database is outdated. Restart TillSync so the host can migrate, then place the order again.'
          : `Could not save order: ${message}`,
      );
    }
    return { row: orders.getById(order.id)!, inserted: true };
  },

  markPrinted(id: string): void {
    db.prepare('UPDATE orders SET printed_at = ? WHERE id = ? AND printed_at IS NULL').run(
      new Date().toISOString(),
      id,
    );
  },

  markPaid(id: string): Order | undefined {
    const existing = orders.getById(id);
    if (!existing || existing.status === 'cancelled') return undefined;
    if (existing.payment_status === 'paid') return existing;
    const now = new Date().toISOString();
    db.prepare(
      `UPDATE orders SET payment_status = 'paid', paid_at = ? WHERE id = ? AND status != 'cancelled'`,
    ).run(now, id);
    return orders.getById(id);
  },

  setServiceCharge(id: string, serviceChargeCents: number): Order | undefined {
    const existing = orders.getById(id);
    if (!existing || existing.status === 'cancelled') return undefined;
    const nextService = Math.max(0, Math.round(serviceChargeCents));
    const prevService = existing.service_charge_cents ?? 0;
    const nextTotal = Math.max(0, existing.total_cents - prevService + nextService);
    db.prepare(
      `UPDATE orders SET service_charge_cents = ?, total_cents = ? WHERE id = ? AND status != 'cancelled'`,
    ).run(nextService, nextTotal, id);
    return orders.getById(id);
  },

  markSynced(id: string): void {
    db.prepare('UPDATE orders SET synced_at = ? WHERE id = ?').run(new Date().toISOString(), id);
  },

  cancel(id: string, cancelledByUserId: string): Order | undefined {
    const now = new Date().toISOString();
    db.prepare(`
      UPDATE orders
      SET status = 'cancelled', cancelled_at = ?, cancelled_by_user_id = ?
      WHERE id = ? AND status != 'cancelled'
    `).run(now, cancelledByUserId, id);
    return orders.getById(id);
  },

  listByDateRange(fromIso: string, toIso: string): OrderWithItems[] {
    const rows = db
      .prepare(
        `SELECT * FROM orders WHERE created_at >= ? AND created_at < ? ORDER BY created_at DESC`,
      )
      .all(fromIso, toIso) as Order[];
    return hydrateOrders(rows);
  },

  /** Prefer this over created_at ranges — day_key is local calendar day (PKT-safe). */
  listByDayKey(dayKey: string): OrderWithItems[] {
    const rows = db
      .prepare(`SELECT * FROM orders WHERE day_key = ? ORDER BY created_at DESC`)
      .all(dayKey) as Order[];
    return hydrateOrders(rows);
  },

  listByDayKeyRange(fromDay: string, toDay: string): OrderWithItems[] {
    const rows = db
      .prepare(
        `SELECT * FROM orders WHERE day_key >= ? AND day_key <= ? ORDER BY created_at DESC`,
      )
      .all(fromDay, toDay) as Order[];
    return hydrateOrders(rows);
  },

  updatePending(
    id: string,
    patch: {
      table_number: string | null;
      table_id: string | null;
      note: string | null;
      total_cents: number;
      order_type: 'dine_in' | 'takeaway' | 'delivery';
    },
  ): Order | undefined {
    const existing = orders.getById(id);
    if (!existing || existing.status === 'cancelled' || existing.printed_at) return undefined;
    db.prepare(
      `UPDATE orders
       SET table_number = ?, table_id = ?, note = ?, total_cents = ?, order_type = ?, service_charge_cents = 0
       WHERE id = ? AND status != 'cancelled' AND printed_at IS NULL`,
    ).run(
      patch.table_number,
      patch.table_id,
      patch.note,
      patch.total_cents,
      patch.order_type,
      id,
    );
    return orders.getById(id);
  },
};

export const orderItems = {
  listByOrder(orderId: string): OrderItemView[] {
    return db
      .prepare(
        `SELECT oi.*, p.name AS product_name
         FROM order_items oi
         LEFT JOIN products p ON p.id = oi.product_id
         WHERE oi.order_id = ?`,
      )
      .all(orderId) as OrderItemView[];
  },

  deleteByOrder(orderId: string): void {
    db.prepare('DELETE FROM order_items WHERE order_id = ?').run(orderId);
  },

  insert(item: OrderItem): OrderItem {
    db.prepare(`
      INSERT INTO order_items (id, order_id, product_id, qty, unit_price_cents, variant_name)
      VALUES (@id, @order_id, @product_id, @qty, @unit_price_cents, @variant_name)
    `).run({ ...item, variant_name: item.variant_name ?? null });
    return getExisting<OrderItem>('order_items', item.id)!;
  },

  insertIdempotent(item: OrderItem): OrderItem {
    const existing = getExisting<OrderItem>('order_items', item.id);
    if (existing) return existing;
    return orderItems.insert(item);
  },
};

export const stockMovements = {
  getById(id: string): StockMovement | undefined {
    return getExisting<StockMovement>('stock_movements', id);
  },

  insertIdempotent(movement: StockMovement): { row: StockMovement; inserted: boolean } {
    const existing = getExisting<StockMovement>('stock_movements', movement.id);
    if (existing) return { row: existing, inserted: false };
    db.prepare(`
      INSERT INTO stock_movements (id, product_id, delta, reason, order_id, created_at)
      VALUES (@id, @product_id, @delta, @reason, @order_id, @created_at)
    `).run(movement);
    return { row: stockMovements.getById(movement.id)!, inserted: true };
  },
};

function settingsMap(): Record<string, string> {
  const rows = db.prepare('SELECT key, value FROM settings').all() as Array<{ key: string; value: string }>;
  return Object.fromEntries(rows.map((r) => [r.key, r.value]));
}

function upsertSetting(key: string, value: string): void {
  db.prepare(
    'INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value',
  ).run(key, value);
}

function parseKitchenPrintMode(raw: string | undefined): HostSettings['kitchen_print_mode'] {
  if (raw === 'always' || raw === 'never' || raw === 'when_no_kds') return raw;
  return 'when_no_kds';
}

export const settings = {
  get(): HostSettings {
    const map = settingsMap();
    return {
      restaurant_name: map.restaurant_name ?? 'TillSync',
      contact_phone: map.contact_phone ?? '',
      address: map.address ?? '',
      customer_printer: map.customer_printer ?? '',
      kitchen_printer: map.kitchen_printer ?? '',
      tax_bps: Number(map.tax_bps ?? 0),
      currency: map.currency ?? 'PKR',
      service_charge_mode: map.service_charge_mode === 'fixed' ? 'fixed' : 'manual',
      service_charge_bps: Number(map.service_charge_bps ?? 0),
      kitchen_print_mode: parseKitchenPrintMode(map.kitchen_print_mode),
      kitchen_alert_minutes: Math.max(1, Number(map.kitchen_alert_minutes ?? 10) || 10),
      hall_display_show_minutes: Math.max(
        1,
        Number(map.hall_display_show_minutes ?? 10) || 10,
      ),
      hall_display_message:
        map.hall_display_message ?? 'Please collect your order when ready',
    };
  },

  /** Stable venue identity — generated once, never regenerated on restart. */
  ensureHostId(): string {
    const map = settingsMap();
    const existing = (map.host_id ?? '').trim();
    if (existing.length > 0) return existing;
    const id = randomUUID();
    upsertSetting('host_id', id);
    return id;
  },

  getHostId(): string {
    return settings.ensureHostId();
  },

  set(patch: Partial<HostSettings>): HostSettings {
    const current = settings.get();
    const next: HostSettings = { ...current, ...patch };
    upsertSetting('restaurant_name', next.restaurant_name);
    upsertSetting('contact_phone', next.contact_phone);
    upsertSetting('address', next.address);
    upsertSetting('customer_printer', next.customer_printer);
    upsertSetting('kitchen_printer', next.kitchen_printer);
    upsertSetting('tax_bps', String(next.tax_bps));
    upsertSetting('currency', next.currency);
    upsertSetting('service_charge_mode', next.service_charge_mode);
    upsertSetting('service_charge_bps', String(next.service_charge_bps));
    upsertSetting('kitchen_print_mode', next.kitchen_print_mode);
    upsertSetting('kitchen_alert_minutes', String(next.kitchen_alert_minutes));
    upsertSetting('hall_display_show_minutes', String(next.hall_display_show_minutes));
    upsertSetting('hall_display_message', next.hall_display_message);
    return next;
  },
};

export function hydrateOrder(order: Order): OrderWithItems {
  return hydrateOrders([order])[0]!;
}

/** Batch hydrate — one items query + one users query for the whole list. */
export function hydrateOrders(orderList: Order[]): OrderWithItems[] {
  if (orderList.length === 0) return [];

  const ids = orderList.map((o) => o.id);
  const placeholders = ids.map(() => '?').join(',');
  const itemRows = db
    .prepare(
      `SELECT oi.*, p.name AS product_name
       FROM order_items oi
       LEFT JOIN products p ON p.id = oi.product_id
       WHERE oi.order_id IN (${placeholders})`,
    )
    .all(...ids) as OrderItemView[];

  const itemsByOrder = new Map<string, OrderItemView[]>();
  for (const item of itemRows) {
    const list = itemsByOrder.get(item.order_id) ?? [];
    list.push(item);
    itemsByOrder.set(item.order_id, list);
  }

  const userIds = [...new Set(orderList.map((o) => o.placed_by_user_id))];
  const nameByUser = new Map<string, string>();
  for (const id of userIds) {
    const u = users.getById(id);
    if (u?.name) nameByUser.set(id, u.name);
  }

  return orderList.map((order) => ({
    ...order,
    display_id: formatOrderCode(order.display_no),
    items: itemsByOrder.get(order.id) ?? [],
    placed_by_name: nameByUser.get(order.placed_by_user_id),
  }));
}

// Re-export module repos so existing `from '../db/db'` barrel stays convenient.
export {
  diningTables,
  getFloorPlan,
  halls,
} from '../../modules/tables/db';
export {
  expenseCategories,
  expenses,
} from '../../modules/expenses/db';
export {
  attendance,
  employees,
  salarySlips,
} from '../../modules/staff/db';
export {
  ingredientMovements,
  ingredients,
  recipes,
} from '../../modules/inventory/db';
