import fs from 'node:fs';
import path from 'node:path';
import { randomUUID } from 'node:crypto';
import bcrypt from 'bcrypt';
import Database from 'better-sqlite3';
import type {
  Category,
  HostSettings,
  Order,
  OrderItem,
  OrderItemView,
  OrderWithItems,
  Product,
  PublicUser,
  StockMovement,
  User,
  UserRole,
} from '../types';

const SCHEMA_VERSION = 2;

const dataDir = path.resolve(__dirname, '../../data');
const dbPath = path.join(dataDir, 'tillsync.sqlite');

if (!fs.existsSync(dataDir)) {
  fs.mkdirSync(dataDir, { recursive: true });
}

export const db = new Database(dbPath);
db.pragma('journal_mode = WAL');
db.pragma('foreign_keys = ON');
db.pragma('busy_timeout = 5000');

export function getDbPath(): string {
  return dbPath;
}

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

function columnExists(table: string, column: string): boolean {
  const cols = db.prepare(`PRAGMA table_info(${table})`).all() as Array<{ name: string }>;
  return cols.some((c) => c.name === column);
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
  dropStaffProductForeignKeys();
  backfillDisplayNumbers();
}

function hasForeignKey(table: string, column: string): boolean {
  const rows = db.prepare(`PRAGMA foreign_key_list(${table})`).all() as Array<{ from: string }>;
  return rows.some((row) => row.from === column);
}

function dropStaffProductForeignKeys(): void {
  const ordersFk = hasForeignKey('orders', 'placed_by_user_id') || hasForeignKey('orders', 'cancelled_by_user_id');
  const itemsFk = hasForeignKey('order_items', 'product_id');
  if (!ordersFk && !itemsFk) return;

  db.pragma('foreign_keys = OFF');
  const tx = db.transaction(() => {
    if (ordersFk) {
      db.exec(`
        CREATE TABLE orders_new (
          id TEXT PRIMARY KEY,
          placed_by_user_id TEXT NOT NULL,
          table_number TEXT,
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
          day_key TEXT,
          display_no INTEGER
        );
        INSERT INTO orders_new (
          id, placed_by_user_id, table_number, status, total_cents, service_charge_cents, note,
          created_at, cancelled_at, cancelled_by_user_id, printed_at, synced_at, source, day_key, display_no
        )
        SELECT
          id, placed_by_user_id, table_number, status, total_cents,
          COALESCE(service_charge_cents, 0), note,
          created_at, cancelled_at, cancelled_by_user_id, printed_at, synced_at, source, day_key, display_no
        FROM orders;
        DROP TABLE orders;
        ALTER TABLE orders_new RENAME TO orders;
        CREATE INDEX IF NOT EXISTS idx_orders_created_at ON orders(created_at);
        CREATE INDEX IF NOT EXISTS idx_orders_status ON orders(status);
      `);
    }
    if (itemsFk) {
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
        SELECT id, order_id, product_id, qty, unit_price_cents, variant_name FROM order_items;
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
  insert.run('restaurant_name', process.env.LOCATION_NAME ?? 'The Daily Grind');
  insert.run('customer_printer', process.env.CUSTOMER_PRINTER ?? process.env.PRINTER_INTERFACE ?? '');
  insert.run('kitchen_printer', process.env.KITCHEN_PRINTER ?? process.env.PRINTER_INTERFACE ?? '');
  insert.run('tax_bps', '0');
  insert.run('currency', 'PKR');
  insert.run('service_charge_mode', 'manual');
  insert.run('service_charge_bps', '0');
  db.prepare(`UPDATE settings SET value = '0' WHERE key = 'tax_bps' AND value = '800'`).run();
}

function seedProductsIfEmpty(): void {
  const count = db.prepare('SELECT COUNT(*) as c FROM products').get() as { c: number };
  if (count.c > 0) return;

  const now = new Date().toISOString();
  const insert = db.prepare(`
    INSERT INTO products (
      id, name, sku, price_cents, stock_qty, category, description, image_url, available, updated_at
    ) VALUES (
      @id, @name, @sku, @price_cents, @stock_qty, @category, @description, @image_url, 1, @updated_at
    )
  `);

  const seed: Array<{
    name: string;
    sku: string;
    price_cents: number;
    stock_qty: number;
    category: string;
    description: string;
    image_url: string;
  }> = [
    {
      name: 'Classic Beef Burger',
      sku: 'BRG-001',
      price_cents: 1450,
      stock_qty: 48,
      category: 'Mains',
      description: '8oz patty, cheddar, house sauce, brioche bun.',
      image_url: 'assets/menu/beef-burger.jpeg',
    },
    {
      name: 'Caesar Salad',
      sku: 'STR-001',
      price_cents: 1200,
      stock_qty: 32,
      category: 'Starters',
      description: 'Romaine, croutons, parmesan, classic dressing.',
      image_url: 'assets/menu/caesar-salad.jpeg',
    },
    {
      name: 'House IPA Draft',
      sku: 'DRK-001',
      price_cents: 750,
      stock_qty: 80,
      category: 'Drinks',
      description: 'Crisp house IPA, served cold in a pint.',
      image_url: 'assets/menu/house-ipa.jpeg',
    },
    {
      name: 'NY Cheesecake',
      sku: 'DST-001',
      price_cents: 900,
      stock_qty: 18,
      category: 'Desserts',
      description: 'New York style slice with strawberry glaze.',
      image_url: 'assets/menu/cheesecake.jpeg',
    },
    {
      name: 'Truffle Risotto',
      sku: 'MNS-002',
      price_cents: 2200,
      stock_qty: 20,
      category: 'Mains',
      description: 'Creamy arborio rice, mushrooms, shaved truffle.',
      image_url: 'assets/menu/truffle-risotto.jpeg',
    },
    {
      name: 'Garlic Fries',
      sku: 'SID-001',
      price_cents: 550,
      stock_qty: 60,
      category: 'Starters',
      description: 'Crispy fries, garlic butter, parsley.',
      image_url: 'assets/menu/beef-burger.jpeg',
    },
    {
      name: 'Sparkling Water',
      sku: 'DRK-002',
      price_cents: 300,
      stock_qty: 72,
      category: 'Drinks',
      description: 'Chilled sparkling mineral water.',
      image_url: 'assets/menu/house-ipa.jpeg',
    },
  ];

  const tx = db.transaction(() => {
    for (const p of seed) {
      insert.run({ ...p, id: randomUUID(), updated_at: now });
    }
  });
  tx();
}

export function seedAdminIfEmpty(): string | null {
  const pin = process.env.ADMIN_PIN ?? '1234';
  const count = db.prepare('SELECT COUNT(*) as c FROM users').get() as { c: number };
  if (count.c === 0) {
    const now = new Date().toISOString();
    db.prepare(`
      INSERT INTO users (id, name, pin_hash, role, active, created_at, updated_at)
      VALUES (@id, @name, @pin_hash, @role, 1, @created_at, @updated_at)
    `).run({
      id: randomUUID(),
      name: 'Admin',
      pin_hash: bcrypt.hashSync(pin, 10),
      role: 'admin',
      created_at: now,
      updated_at: now,
    });
    db.prepare(`INSERT OR REPLACE INTO settings (key, value) VALUES ('default_admin_ready', '1')`).run();
    return pin;
  }

  const ready = db.prepare(`SELECT value FROM settings WHERE key = 'default_admin_ready'`).get() as
    | { value: string }
    | undefined;
  if (!ready) {
    const admin = db.prepare(`SELECT id FROM users WHERE lower(name) = 'admin'`).get() as { id: string } | undefined;
    if (admin) {
      db.prepare(`UPDATE users SET pin_hash = ?, updated_at = ? WHERE id = ?`).run(
        bcrypt.hashSync(pin, 10),
        new Date().toISOString(),
        admin.id,
      );
    }
    db.prepare(`INSERT OR REPLACE INTO settings (key, value) VALUES ('default_admin_ready', '1')`).run();
    return pin;
  }

  return null;
}

function seedCategoriesIfEmpty(): void {
  const count = db.prepare('SELECT COUNT(*) as c FROM categories').get() as { c: number };
  if (count.c > 0) return;
  const fromProducts = db
    .prepare(
      `SELECT DISTINCT category AS name FROM products
       WHERE deleted = 0 AND category IS NOT NULL AND trim(category) != ''
       ORDER BY category`,
    )
    .all() as Array<{ name: string }>;
  const names = new Set<string>(['Mains', 'Starters', 'Drinks', 'Desserts']);
  for (const row of fromProducts) names.add(row.name);
  const now = new Date().toISOString();
  const insert = db.prepare(
    `INSERT INTO categories (id, name, sort_order, created_at) VALUES (?, ?, ?, ?)`,
  );
  let order = 0;
  for (const name of names) {
    insert.run(randomUUID(), name, order, now);
    order += 1;
  }
}

migrate();
ensureColumns();
seedSettings();
seedProductsIfEmpty();
seedCategoriesIfEmpty();

function getExisting<T>(table: string, id: string): T | undefined {
  return db.prepare(`SELECT * FROM ${table} WHERE id = ?`).get(id) as T | undefined;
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
  }): PublicUser {
    const now = new Date().toISOString();
    const row: User = {
      id: randomUUID(),
      name: input.name,
      pin_hash: bcrypt.hashSync(input.pin, 10),
      role: input.role,
      active: input.active ?? 1,
      created_at: now,
      updated_at: now,
    };
    db.prepare(`
      INSERT INTO users (id, name, pin_hash, role, active, created_at, updated_at)
      VALUES (@id, @name, @pin_hash, @role, @active, @created_at, @updated_at)
    `).run(row);
    return toPublicUser(row);
  },

  update(
    id: string,
    patch: { name?: string; pin?: string; role?: UserRole; active?: number },
  ): PublicUser | undefined {
    const existing = users.getById(id);
    if (!existing) return undefined;
    const next: User = {
      ...existing,
      name: patch.name ?? existing.name,
      pin_hash: patch.pin ? bcrypt.hashSync(patch.pin, 10) : existing.pin_hash,
      role: patch.role ?? existing.role,
      active: patch.active ?? existing.active,
      updated_at: new Date().toISOString(),
    };
    db.prepare(`
      UPDATE users
      SET name = @name, pin_hash = @pin_hash, role = @role, active = @active, updated_at = @updated_at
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

  insert(name: string): Category {
    const max = db.prepare('SELECT COALESCE(MAX(sort_order), -1) as m FROM categories').get() as { m: number };
    const row: Category = {
      id: randomUUID(),
      name,
      sort_order: max.m + 1,
      created_at: new Date().toISOString(),
    };
    db.prepare(
      `INSERT INTO categories (id, name, sort_order, created_at) VALUES (@id, @name, @sort_order, @created_at)`,
    ).run(row);
    return row;
  },

  update(id: string, name: string): Category | undefined {
    const existing = categories.getById(id);
    if (!existing) return undefined;
    db.prepare('UPDATE categories SET name = ? WHERE id = ?').run(name, id);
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
      .prepare('SELECT * FROM products WHERE deleted = 0 ORDER BY category, name')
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
    db.prepare(`
      UPDATE products
      SET stock_qty = stock_qty + @delta, updated_at = @now
      WHERE id = @id
    `).run({ id: productId, delta, now });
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
    const dayKey = localDayKey(order.created_at);
    const displayNo = nextDisplayNo(dayKey);
    const row = { ...order, day_key: dayKey, display_no: displayNo };
    db.prepare(`
      INSERT INTO orders (
        id, placed_by_user_id, table_number, status, total_cents, service_charge_cents, note,
        created_at, cancelled_at, cancelled_by_user_id, printed_at, synced_at, source,
        day_key, display_no
      ) VALUES (
        @id, @placed_by_user_id, @table_number, @status, @total_cents, @service_charge_cents, @note,
        @created_at, @cancelled_at, @cancelled_by_user_id, @printed_at, @synced_at, @source,
        @day_key, @display_no
      )
    `).run({ ...row, service_charge_cents: order.service_charge_cents ?? 0 });
    return { row: orders.getById(order.id)!, inserted: true };
  },

  markPrinted(id: string): void {
    db.prepare('UPDATE orders SET printed_at = ? WHERE id = ? AND printed_at IS NULL').run(
      new Date().toISOString(),
      id,
    );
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
    return rows.map((order) => hydrateOrder(order));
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

  insertIdempotent(item: OrderItem): OrderItem {
    const existing = getExisting<OrderItem>('order_items', item.id);
    if (existing) return existing;
    db.prepare(`
      INSERT INTO order_items (id, order_id, product_id, qty, unit_price_cents, variant_name)
      VALUES (@id, @order_id, @product_id, @qty, @unit_price_cents, @variant_name)
    `).run({ ...item, variant_name: item.variant_name ?? null });
    return getExisting<OrderItem>('order_items', item.id)!;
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

export const settings = {
  get(): HostSettings {
    const rows = db.prepare('SELECT key, value FROM settings').all() as Array<{ key: string; value: string }>;
    const map = Object.fromEntries(rows.map((r) => [r.key, r.value]));
    return {
      restaurant_name: map.restaurant_name ?? 'The Daily Grind',
      customer_printer: map.customer_printer ?? '',
      kitchen_printer: map.kitchen_printer ?? '',
      tax_bps: Number(map.tax_bps ?? 0),
      currency: map.currency ?? 'PKR',
      service_charge_mode: map.service_charge_mode === 'fixed' ? 'fixed' : 'manual',
      service_charge_bps: Number(map.service_charge_bps ?? 0),
    };
  },

  set(patch: Partial<HostSettings>): HostSettings {
    const current = settings.get();
    const next: HostSettings = { ...current, ...patch };
    const upsert = db.prepare('INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value');
    upsert.run('restaurant_name', next.restaurant_name);
    upsert.run('customer_printer', next.customer_printer);
    upsert.run('kitchen_printer', next.kitchen_printer);
    upsert.run('tax_bps', String(next.tax_bps));
    upsert.run('currency', next.currency);
    upsert.run('service_charge_mode', next.service_charge_mode);
    upsert.run('service_charge_bps', String(next.service_charge_bps));
    return next;
  },
};

export function hydrateOrder(order: Order): OrderWithItems {
  const placer = users.getById(order.placed_by_user_id);
  return {
    ...order,
    display_id: formatOrderCode(order.display_no),
    items: orderItems.listByOrder(order.id),
    placed_by_name: placer?.name,
  };
}

export function withTransaction<T>(fn: () => T): T {
  return db.transaction(fn)();
}

export { bcrypt };
