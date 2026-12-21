import fs from 'node:fs';
import path from 'node:path';
import { randomUUID } from 'node:crypto';
import bcrypt from 'bcrypt';
import Database from 'better-sqlite3';
import type {
  AttendanceDay,
  AttendanceDayView,
  BusinessDay,
  BusinessDayState,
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
} from '../types';

const SCHEMA_VERSION = 2;

/** Override with TILLSYNC_DB_PATH for tests (temp file). Default: server/data/tillsync.sqlite */
const configuredDbPath = process.env.TILLSYNC_DB_PATH?.trim();
const dataDir = configuredDbPath
  ? path.dirname(path.resolve(configuredDbPath))
  : path.resolve(__dirname, '../../data');
const dbPath = configuredDbPath
  ? path.resolve(configuredDbPath)
  : path.join(dataDir, 'tillsync.sqlite');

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
  if (!columnExists('products', 'sort_order')) {
    db.exec(`ALTER TABLE products ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0`);
    const rows = db
      .prepare('SELECT id FROM products WHERE deleted = 0 ORDER BY updated_at ASC, name ASC')
      .all() as Array<{ id: string }>;
    const setOrder = db.prepare('UPDATE products SET sort_order = ? WHERE id = ?');
    const tx = db.transaction(() => {
      rows.forEach((row, index) => setOrder.run(index, row.id));
    });
    tx();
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
  db.exec(`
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
  db.exec(`
    CREATE TABLE IF NOT EXISTS employees (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      phone TEXT,
      email TEXT,
      job_title TEXT,
      joining_date TEXT NOT NULL,
      active INTEGER NOT NULL DEFAULT 1,
      notes TEXT,
      fingerprint_template TEXT,
      fingerprint_enrolled_at TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_employees_name ON employees(name);
    CREATE TABLE IF NOT EXISTS attendance_days (
      id TEXT PRIMARY KEY,
      employee_id TEXT NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
      day_key TEXT NOT NULL,
      check_in_at TEXT,
      check_out_at TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      UNIQUE(employee_id, day_key)
    );
    CREATE INDEX IF NOT EXISTS idx_attendance_days_day ON attendance_days(day_key);
    CREATE INDEX IF NOT EXISTS idx_attendance_days_employee ON attendance_days(employee_id);
    CREATE TABLE IF NOT EXISTS salary_slips (
      id TEXT PRIMARY KEY,
      employee_id TEXT NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
      from_date TEXT NOT NULL,
      to_date TEXT NOT NULL,
      hourly_rate_cents INTEGER NOT NULL,
      total_minutes INTEGER NOT NULL,
      days_worked INTEGER NOT NULL DEFAULT 0,
      gross_cents INTEGER NOT NULL,
      generated_at TEXT NOT NULL,
      generated_by_user_id TEXT
    );
    CREATE INDEX IF NOT EXISTS idx_salary_slips_employee ON salary_slips(employee_id);
  `);
  if (!columnExists('salary_slips', 'days_worked')) {
    db.exec(`ALTER TABLE salary_slips ADD COLUMN days_worked INTEGER NOT NULL DEFAULT 0`);
  }
  ensureInventoryTables();
  ensureExpenseTables();
  dropStaffProductForeignKeys();
  // Must run AFTER FK rebuild — that rebuild used to drop these columns.
  ensurePaymentColumns();
  backfillDisplayNumbers();
  ensureBusinessDays();
}

function ensureInventoryTables(): void {
  db.exec(`
    CREATE TABLE IF NOT EXISTS ingredients (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL UNIQUE,
      unit TEXT NOT NULL,
      stock_qty REAL NOT NULL DEFAULT 0,
      low_stock_qty REAL NOT NULL DEFAULT 0,
      active INTEGER NOT NULL DEFAULT 1,
      updated_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS recipes (
      id TEXT PRIMARY KEY,
      product_id TEXT NOT NULL,
      variant_id TEXT,
      updated_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS recipe_lines (
      id TEXT PRIMARY KEY,
      recipe_id TEXT NOT NULL REFERENCES recipes(id) ON DELETE CASCADE,
      ingredient_id TEXT NOT NULL REFERENCES ingredients(id),
      qty REAL NOT NULL
    );
    CREATE TABLE IF NOT EXISTS ingredient_movements (
      id TEXT PRIMARY KEY,
      ingredient_id TEXT NOT NULL,
      delta REAL NOT NULL,
      reason TEXT NOT NULL,
      order_id TEXT,
      note TEXT,
      created_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_recipes_product_id ON recipes(product_id);
    CREATE INDEX IF NOT EXISTS idx_recipe_lines_recipe_id ON recipe_lines(recipe_id);
    CREATE INDEX IF NOT EXISTS idx_ingredient_movements_ingredient_id ON ingredient_movements(ingredient_id);
  `);
}

function ensureExpenseTables(): void {
  db.exec(`
    CREATE TABLE IF NOT EXISTS expense_categories (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL UNIQUE,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS expenses (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      description TEXT,
      category_id TEXT NOT NULL REFERENCES expense_categories(id),
      amount_cents INTEGER NOT NULL,
      image_url TEXT,
      spent_at TEXT NOT NULL,
      created_by_user_id TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      deleted INTEGER NOT NULL DEFAULT 0
    );
    CREATE INDEX IF NOT EXISTS idx_expenses_spent_at ON expenses(spent_at);
    CREATE INDEX IF NOT EXISTS idx_expenses_category_id ON expenses(category_id);
  `);
  seedExpenseCategories();
}

function seedExpenseCategories(): void {
  const count = db.prepare('SELECT COUNT(*) AS c FROM expense_categories').get() as { c: number };
  if (count.c > 0) return;
  const now = new Date().toISOString();
  const defaults = ['Rent', 'Utilities', 'Supplies', 'Wages', 'Other'];
  const insert = db.prepare(
    `INSERT INTO expense_categories (id, name, sort_order, created_at) VALUES (?, ?, ?, ?)`,
  );
  defaults.forEach((name, i) => {
    insert.run(randomUUID(), name, i, now);
  });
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
          display_no INTEGER,
          business_day_id TEXT
        );
        INSERT INTO orders_new (
          id, placed_by_user_id, table_number, table_id, status, total_cents, service_charge_cents, note,
          created_at, cancelled_at, cancelled_by_user_id, printed_at, synced_at, source, order_type,
          payment_status, paid_at, day_key, display_no, business_day_id
        )
        SELECT
          id, placed_by_user_id, table_number, ${tableIdExpr}, status, total_cents,
          ${serviceExpr}, note,
          created_at, cancelled_at, cancelled_by_user_id, printed_at, synced_at, ${sourceExpr},
          ${orderTypeExpr},
          ${paymentExpr},
          ${paidAtExpr},
          ${dayKeyExpr}, ${displayNoExpr},
          ${columnExists('orders', 'business_day_id') ? 'business_day_id' : 'NULL'}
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

function nextDisplayNo(businessDayId: string, dayKey: string): number {
  const row = db
    .prepare(
      `SELECT COALESCE(MAX(display_no), 0) AS m FROM orders
       WHERE business_day_id = ?
          OR (business_day_id IS NULL AND day_key = ?)`,
    )
    .get(businessDayId, dayKey) as { m: number };
  return row.m + 1;
}

function localMidnightIso(dayKey: string): string {
  return new Date(`${dayKey}T00:00:00`).toISOString();
}

function addDayKey(dayKey: string, delta: number): string {
  const [year, month, day] = dayKey.split('-').map((part) => Number(part));
  const d = new Date(year, (month || 1) - 1, (day || 1) + delta);
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const dd = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${dd}`;
}

function tableExists(name: string): boolean {
  const row = db.prepare(`SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?`).get(name) as
    | { name: string }
    | undefined;
  return Boolean(row);
}

function readBusinessDay(id: string): BusinessDay | undefined {
  return db.prepare(`SELECT id, day_key, started_at, ended_at FROM business_days WHERE id = ?`).get(id) as
    | BusinessDay
    | undefined;
}

function currentBusinessDayId(): string | null {
  const row = db.prepare(`SELECT value FROM settings WHERE key = 'current_business_day_id'`).get() as
    | { value: string }
    | undefined;
  const id = row?.value?.trim();
  return id ? id : null;
}

function setCurrentBusinessDayId(id: string): void {
  upsertSetting('current_business_day_id', id);
}

function insertBusinessDay(day: BusinessDay): void {
  db.prepare(
    `INSERT INTO business_days (id, day_key, started_at, ended_at) VALUES (@id, @day_key, @started_at, @ended_at)`,
  ).run(day);
}

function ensureBusinessDays(): void {
  db.exec(`
    CREATE TABLE IF NOT EXISTS business_days (
      id TEXT PRIMARY KEY,
      day_key TEXT NOT NULL,
      started_at TEXT NOT NULL,
      ended_at TEXT
    );
    CREATE INDEX IF NOT EXISTS idx_business_days_day_key ON business_days(day_key);
    CREATE INDEX IF NOT EXISTS idx_business_days_started_at ON business_days(started_at);
  `);
  if (!columnExists('orders', 'business_day_id')) {
    db.exec(`ALTER TABLE orders ADD COLUMN business_day_id TEXT`);
  }
  db.exec(`CREATE INDEX IF NOT EXISTS idx_orders_business_day_id ON orders(business_day_id)`);

  const existingOpenId = currentBusinessDayId();
  const existingOpen = existingOpenId ? readBusinessDay(existingOpenId) : undefined;
  if (existingOpen && !existingOpen.ended_at) {
    db.prepare(
      `UPDATE orders SET business_day_id = ? WHERE business_day_id IS NULL AND day_key = ?`,
    ).run(existingOpen.id, existingOpen.day_key);
    return;
  }

  const calendarToday = localDayKey();
  const latest = db
    .prepare(`SELECT created_at, day_key FROM orders ORDER BY created_at DESC LIMIT 1`)
    .get() as { created_at: string; day_key: string | null } | undefined;

  let openDayKey = calendarToday;
  if (latest) {
    const latestKey = (latest.day_key && latest.day_key.trim()) || localDayKey(latest.created_at);
    const hour = new Date().getHours();
    // Night shift: after midnight, keep yesterday open until staff press Day End.
    if (latestKey === calendarToday) {
      openDayKey = calendarToday;
    } else if (latestKey === addDayKey(calendarToday, -1) && hour < 6) {
      openDayKey = latestKey;
    }
  }

  const keys = db
    .prepare(`SELECT DISTINCT COALESCE(NULLIF(day_key, ''), '') AS day_key FROM orders`)
    .all() as Array<{ day_key: string }>;
  const uniqueKeys = new Set<string>();
  for (const row of keys) {
    uniqueKeys.add(row.day_key || calendarToday);
  }
  uniqueKeys.add(openDayKey);

  const insertClosed = db.prepare(
    `INSERT INTO business_days (id, day_key, started_at, ended_at)
     SELECT ?, ?, ?, ?
     WHERE NOT EXISTS (SELECT 1 FROM business_days WHERE day_key = ? AND ended_at IS NOT NULL)`,
  );

  const tx = db.transaction(() => {
    for (const dayKey of uniqueKeys) {
      if (dayKey === openDayKey) continue;
      const first = db
        .prepare(`SELECT MIN(created_at) AS started FROM orders WHERE COALESCE(NULLIF(day_key, ''), ?) = ?`)
        .get(calendarToday, dayKey) as { started: string | null };
      const last = db
        .prepare(`SELECT MAX(created_at) AS ended FROM orders WHERE COALESCE(NULLIF(day_key, ''), ?) = ?`)
        .get(calendarToday, dayKey) as { ended: string | null };
      const started = first.started ?? localMidnightIso(dayKey);
      const ended = last.ended ?? started;
      insertClosed.run(randomUUID(), dayKey, started, ended, dayKey);
    }

    let open = db
      .prepare(`SELECT id, day_key, started_at, ended_at FROM business_days WHERE day_key = ? AND ended_at IS NULL LIMIT 1`)
      .get(openDayKey) as BusinessDay | undefined;
    if (!open) {
      open = {
        id: randomUUID(),
        day_key: openDayKey,
        started_at: localMidnightIso(openDayKey),
        ended_at: null,
      };
      insertBusinessDay(open);
    }
    setCurrentBusinessDayId(open.id);

    const days = db.prepare(`SELECT id, day_key FROM business_days`).all() as Array<{ id: string; day_key: string }>;
    const assign = db.prepare(
      `UPDATE orders SET business_day_id = ? WHERE business_day_id IS NULL AND COALESCE(NULLIF(day_key, ''), ?) = ?`,
    );
    for (const day of days) {
      assign.run(day.id, calendarToday, day.day_key);
    }
  });
  tx();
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

try {
migrate();
  ensureColumns();
  seedSettings();
} catch (err) {
  console.error('[db] startup migration failed — host cannot start safely:', err);
  throw err;
}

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

export const expenseCategories = {
  list(): ExpenseCategory[] {
    return db
      .prepare('SELECT * FROM expense_categories ORDER BY sort_order, name COLLATE NOCASE')
      .all() as ExpenseCategory[];
  },

  getById(id: string): ExpenseCategory | undefined {
    return getExisting<ExpenseCategory>('expense_categories', id);
  },

  getByName(name: string): ExpenseCategory | undefined {
    return db
      .prepare('SELECT * FROM expense_categories WHERE lower(name) = lower(?)')
      .get(name) as ExpenseCategory | undefined;
  },

  insert(name: string): ExpenseCategory {
    const max = db
      .prepare('SELECT COALESCE(MAX(sort_order), -1) as m FROM expense_categories')
      .get() as { m: number };
    const row: ExpenseCategory = {
      id: randomUUID(),
      name,
      sort_order: max.m + 1,
      created_at: new Date().toISOString(),
    };
    db.prepare(
      `INSERT INTO expense_categories (id, name, sort_order, created_at)
       VALUES (@id, @name, @sort_order, @created_at)`,
    ).run(row);
    return row;
  },

  update(id: string, name: string): ExpenseCategory | undefined {
    const existing = expenseCategories.getById(id);
    if (!existing) return undefined;
    db.prepare('UPDATE expense_categories SET name = ? WHERE id = ?').run(name, id);
    return expenseCategories.getById(id);
  },

  remove(id: string): boolean {
    const existing = expenseCategories.getById(id);
    if (!existing) return false;
    const used = db
      .prepare('SELECT COUNT(*) AS c FROM expenses WHERE category_id = ? AND deleted = 0')
      .get(id) as { c: number };
    if (used.c > 0) {
      throw new Error('Category is in use by expenses');
    }
    db.prepare('DELETE FROM expense_categories WHERE id = ?').run(id);
    return true;
  },
};

export const expenses = {
  list(opts?: { from?: string; to?: string }): ExpenseView[] {
    const from = opts?.from;
    const to = opts?.to;
    let sql = `
      SELECT e.*, c.name AS category_name
      FROM expenses e
      JOIN expense_categories c ON c.id = e.category_id
      WHERE e.deleted = 0`;
    const params: string[] = [];
    if (from) {
      sql += ` AND substr(e.spent_at, 1, 10) >= ?`;
      params.push(from.slice(0, 10));
    }
    if (to) {
      sql += ` AND substr(e.spent_at, 1, 10) <= ?`;
      params.push(to.slice(0, 10));
    }
    sql += ` ORDER BY e.spent_at DESC, e.created_at DESC`;
    return db.prepare(sql).all(...params) as ExpenseView[];
  },

  getById(id: string): ExpenseView | undefined {
    return db
      .prepare(
        `SELECT e.*, c.name AS category_name
         FROM expenses e
         JOIN expense_categories c ON c.id = e.category_id
         WHERE e.id = ?`,
      )
      .get(id) as ExpenseView | undefined;
  },

  upsert(input: {
    id?: string;
    title: string;
    description?: string | null;
    category_id: string;
    amount_cents: number;
    image_url?: string | null;
    spent_at: string;
    created_by_user_id?: string | null;
  }): ExpenseView {
    const now = new Date().toISOString();
    const id = input.id ?? randomUUID();
    const existing = getExisting<Expense>('expenses', id);
    const row: Expense = {
      id,
      title: input.title,
      description: input.description ?? null,
      category_id: input.category_id,
      amount_cents: input.amount_cents,
      image_url: input.image_url ?? null,
      spent_at: input.spent_at,
      created_by_user_id: existing?.created_by_user_id ?? input.created_by_user_id ?? null,
      created_at: existing?.created_at ?? now,
      updated_at: now,
      deleted: 0,
    };
    if (existing) {
      db.prepare(`
        UPDATE expenses SET
          title = @title,
          description = @description,
          category_id = @category_id,
          amount_cents = @amount_cents,
          image_url = @image_url,
          spent_at = @spent_at,
          updated_at = @updated_at,
          deleted = 0
        WHERE id = @id
      `).run(row);
    } else {
      db.prepare(`
        INSERT INTO expenses (
          id, title, description, category_id, amount_cents, image_url, spent_at,
          created_by_user_id, created_at, updated_at, deleted
        ) VALUES (
          @id, @title, @description, @category_id, @amount_cents, @image_url, @spent_at,
          @created_by_user_id, @created_at, @updated_at, @deleted
        )
      `).run(row);
    }
    return expenses.getById(id)!;
  },

  softDelete(id: string): boolean {
    const existing = getExisting<Expense>('expenses', id);
    if (!existing || existing.deleted === 1) return false;
    db.prepare(
      `UPDATE expenses SET deleted = 1, updated_at = ? WHERE id = ?`,
    ).run(new Date().toISOString(), id);
    return true;
  },
};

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

export const products = {
  list(): Product[] {
    return db
      .prepare('SELECT * FROM products WHERE deleted = 0 ORDER BY sort_order ASC, name ASC')
      .all() as Product[];
  },

  getById(id: string): Product | undefined {
    return getExisting<Product>('products', id);
  },

  nextSortOrder(): number {
    const row = db.prepare('SELECT COALESCE(MAX(sort_order), -1) as m FROM products WHERE deleted = 0').get() as {
      m: number;
    };
    return row.m + 1;
  },

  upsert(product: Product): Product {
    const existing = getExisting<Product>('products', product.id);
    const row = {
      ...product,
      sku: existing?.sku ?? product.sku ?? null,
      sort_order:
        product.sort_order ?? existing?.sort_order ?? products.nextSortOrder(),
      deleted: 0,
    };
    if (existing) {
      db.prepare(`
        UPDATE products
        SET name = @name, sku = @sku, price_cents = @price_cents, stock_qty = @stock_qty,
            category = @category, description = @description, image_url = @image_url,
            available = @available, track_qty = @track_qty, variants = @variants,
            sort_order = @sort_order, deleted = 0, updated_at = @updated_at
        WHERE id = @id
      `).run(row);
      return products.getById(product.id)!;
    }
    db.prepare(`
      INSERT INTO products (
        id, name, sku, price_cents, stock_qty, category, description, image_url,
        available, track_qty, variants, deleted, sort_order, updated_at
      ) VALUES (
        @id, @name, @sku, @price_cents, @stock_qty, @category, @description, @image_url,
        @available, @track_qty, @variants, 0, @sort_order, @updated_at
      )
    `).run(row);
    return products.getById(product.id)!;
  },

  reorder(orderedIds: string[]): Product[] {
    const unique = [...new Set(orderedIds)];
    const update = db.prepare(
      `UPDATE products SET sort_order = @sort_order, updated_at = @updated_at WHERE id = @id AND deleted = 0`,
    );
    const now = new Date().toISOString();
    const tx = db.transaction(() => {
      unique.forEach((id, index) => {
        update.run({ id, sort_order: index, updated_at: now });
      });
    });
    tx();
    return products.list();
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

export const businessDays = {
  current(): BusinessDay {
    ensureBusinessDays();
    const id = currentBusinessDayId();
    const row = id ? readBusinessDay(id) : undefined;
    if (row && !row.ended_at) return row;
    throw new Error('No open business day');
  },

  previous(): BusinessDay | null {
    const current = businessDays.current();
    const row = db
      .prepare(
        `SELECT id, day_key, started_at, ended_at FROM business_days
         WHERE ended_at IS NOT NULL AND id != ?
         ORDER BY ended_at DESC LIMIT 1`,
      )
      .get(current.id) as BusinessDay | undefined;
    return row ?? null;
  },

  state(): BusinessDayState {
    return { current: businessDays.current(), previous: businessDays.previous() };
  },

  forTimestamp(iso?: string | null): BusinessDay | undefined {
    if (!tableExists('business_days')) return undefined;
    const stamp = iso && iso.trim() ? iso : new Date().toISOString();
    const row = db
      .prepare(
        `SELECT id, day_key, started_at, ended_at FROM business_days
         WHERE started_at <= ?
           AND (ended_at IS NULL OR ended_at > ?)
         ORDER BY started_at DESC LIMIT 1`,
      )
      .get(stamp, stamp) as BusinessDay | undefined;
    return row;
  },

  endCurrent(): BusinessDayState {
    const current = businessDays.current();
    const now = new Date();
    const endedAt = now.toISOString();
    const calendarToday = localDayKey();
    const nextDayKey = calendarToday > current.day_key ? calendarToday : current.day_key;

    const tx = db.transaction(() => {
      db.prepare(`UPDATE business_days SET ended_at = ? WHERE id = ? AND ended_at IS NULL`).run(endedAt, current.id);
      const next: BusinessDay = {
        id: randomUUID(),
        day_key: nextDayKey,
        started_at: endedAt,
        ended_at: null,
      };
      insertBusinessDay(next);
      setCurrentBusinessDayId(next.id);
    });
    tx();
    return businessDays.state();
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
    const session = businessDays.forTimestamp(order.created_at) ?? businessDays.current();
    const dayKey = session.day_key;
    const displayNo = nextDisplayNo(session.id, dayKey);
    const row = { ...order, day_key: dayKey, display_no: displayNo, business_day_id: session.id };
    try {
    db.prepare(`
        INSERT INTO orders (
          id, placed_by_user_id, table_number, table_id, status, total_cents, service_charge_cents, note,
          created_at, cancelled_at, cancelled_by_user_id, printed_at, synced_at, source, order_type,
          payment_status, paid_at, day_key, display_no, business_day_id
        ) VALUES (
          @id, @placed_by_user_id, @table_number, @table_id, @status, @total_cents, @service_charge_cents, @note,
          @created_at, @cancelled_at, @cancelled_by_user_id, @printed_at, @synced_at, @source, @order_type,
          @payment_status, @paid_at, @day_key, @display_no, @business_day_id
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
    return rows.map((order) => hydrateOrder(order));
  },

  /** Prefer this over created_at ranges — day_key is the business day, not midnight. */
  listByDayKey(dayKey: string): OrderWithItems[] {
    const rows = db
      .prepare(`SELECT * FROM orders WHERE day_key = ? ORDER BY created_at DESC`)
      .all(dayKey) as Order[];
    return rows.map((order) => hydrateOrder(order));
  },

  listCurrentBusinessDay(): OrderWithItems[] {
    const current = businessDays.current();
    const rows = db
      .prepare(
        `SELECT * FROM orders
         WHERE business_day_id = ?
            OR (business_day_id IS NULL AND day_key = ?)
         ORDER BY created_at DESC`,
      )
      .all(current.id, current.day_key) as Order[];
    return rows.map((order) => hydrateOrder(order));
  },

  listByDayKeyRange(fromDay: string, toDay: string): OrderWithItems[] {
    const rows = db
      .prepare(
        `SELECT * FROM orders WHERE day_key >= ? AND day_key <= ? ORDER BY created_at DESC`,
      )
      .all(fromDay, toDay) as Order[];
    return rows.map((order) => hydrateOrder(order));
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

function toEmployeePublic(row: Employee): EmployeePublic {
  const { fingerprint_template: _t, ...rest } = row;
  return {
    ...rest,
    fingerprint_enrolled: Boolean(row.fingerprint_template && row.fingerprint_template.length > 0),
  };
}

function localDayKeyFromDate(d = new Date()): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function workedMinutes(checkIn: string | null, checkOut: string | null): number {
  if (!checkIn || !checkOut) return 0;
  const a = Date.parse(checkIn);
  const b = Date.parse(checkOut);
  if (!Number.isFinite(a) || !Number.isFinite(b) || b <= a) return 0;
  return Math.round((b - a) / 60000);
}

export const employees = {
  list(activeOnly = false): EmployeePublic[] {
    const rows = (
      activeOnly
        ? db.prepare('SELECT * FROM employees WHERE active = 1 ORDER BY name').all()
        : db.prepare('SELECT * FROM employees ORDER BY name').all()
    ) as Employee[];
    return rows.map(toEmployeePublic);
  },

  getById(id: string): Employee | undefined {
    return getExisting<Employee>('employees', id);
  },

  getPublic(id: string): EmployeePublic | undefined {
    const row = employees.getById(id);
    return row ? toEmployeePublic(row) : undefined;
  },

  findByFingerprint(template: string): Employee | undefined {
    if (!template) return undefined;
    return db
      .prepare('SELECT * FROM employees WHERE fingerprint_template = ? AND active = 1')
      .get(template) as Employee | undefined;
  },

  create(input: {
    name: string;
    phone?: string | null;
    email?: string | null;
    job_title?: string | null;
    joining_date: string;
    notes?: string | null;
    active?: boolean;
  }): EmployeePublic {
    const now = new Date().toISOString();
    const row: Employee = {
      id: randomUUID(),
      name: input.name.trim(),
      phone: input.phone?.trim() || null,
      email: input.email?.trim() || null,
      job_title: input.job_title?.trim() || null,
      joining_date: input.joining_date,
      active: input.active === false ? 0 : 1,
      notes: input.notes?.trim() || null,
      fingerprint_template: null,
      fingerprint_enrolled_at: null,
      created_at: now,
      updated_at: now,
    };
    db.prepare(`
      INSERT INTO employees (
        id, name, phone, email, job_title, joining_date, active, notes,
        fingerprint_template, fingerprint_enrolled_at, created_at, updated_at
      ) VALUES (
        @id, @name, @phone, @email, @job_title, @joining_date, @active, @notes,
        @fingerprint_template, @fingerprint_enrolled_at, @created_at, @updated_at
      )
    `).run(row);
    return toEmployeePublic(row);
  },

  update(
    id: string,
    patch: Partial<{
      name: string;
      phone: string | null;
      email: string | null;
      job_title: string | null;
      joining_date: string;
      notes: string | null;
      active: boolean;
    }>,
  ): EmployeePublic {
    const existing = employees.getById(id);
    if (!existing) throw new Error('Employee not found');
    const next: Employee = {
      ...existing,
      name: patch.name?.trim() ?? existing.name,
      phone: patch.phone !== undefined ? patch.phone?.trim() || null : existing.phone,
      email: patch.email !== undefined ? patch.email?.trim() || null : existing.email,
      job_title: patch.job_title !== undefined ? patch.job_title?.trim() || null : existing.job_title,
      joining_date: patch.joining_date ?? existing.joining_date,
      notes: patch.notes !== undefined ? patch.notes?.trim() || null : existing.notes,
      active: patch.active === undefined ? existing.active : patch.active ? 1 : 0,
      updated_at: new Date().toISOString(),
    };
    db.prepare(`
      UPDATE employees SET
        name = @name, phone = @phone, email = @email, job_title = @job_title,
        joining_date = @joining_date, active = @active, notes = @notes, updated_at = @updated_at
      WHERE id = @id
    `).run(next);
    return toEmployeePublic(next);
  },

  enrollFingerprint(id: string, template: string): EmployeePublic {
    const existing = employees.getById(id);
    if (!existing) throw new Error('Employee not found');
    const trimmed = template.trim();
    if (!trimmed) throw new Error('Fingerprint template required');
    const clash = db
      .prepare('SELECT id FROM employees WHERE fingerprint_template = ? AND id != ?')
      .get(trimmed, id) as { id: string } | undefined;
    if (clash) throw new Error('This fingerprint is already enrolled to another staff member');
    const now = new Date().toISOString();
    db.prepare(`
      UPDATE employees SET fingerprint_template = ?, fingerprint_enrolled_at = ?, updated_at = ?
      WHERE id = ?
    `).run(trimmed, now, now, id);
    return employees.getPublic(id)!;
  },

  clearFingerprint(id: string): EmployeePublic {
    const existing = employees.getById(id);
    if (!existing) throw new Error('Employee not found');
    const now = new Date().toISOString();
    db.prepare(`
      UPDATE employees SET fingerprint_template = NULL, fingerprint_enrolled_at = NULL, updated_at = ?
      WHERE id = ?
    `).run(now, id);
    return employees.getPublic(id)!;
  },
};

export const attendance = {
  listByRange(fromDay: string, toDay: string, employeeId?: string): AttendanceDayView[] {
    const rows = (
      employeeId
        ? db
            .prepare(
              `SELECT a.*, e.name AS employee_name
               FROM attendance_days a
               JOIN employees e ON e.id = a.employee_id
               WHERE a.day_key >= ? AND a.day_key <= ? AND a.employee_id = ?
               ORDER BY a.day_key DESC, e.name ASC`,
            )
            .all(fromDay, toDay, employeeId)
        : db
            .prepare(
              `SELECT a.*, e.name AS employee_name
               FROM attendance_days a
               JOIN employees e ON e.id = a.employee_id
               WHERE a.day_key >= ? AND a.day_key <= ?
               ORDER BY a.day_key DESC, e.name ASC`,
            )
            .all(fromDay, toDay)
    ) as Array<AttendanceDay & { employee_name: string }>;
    return rows.map((row) => ({
      ...row,
      worked_minutes: workedMinutes(row.check_in_at, row.check_out_at),
    }));
  },

  getTodayForEmployee(employeeId: string, dayKey = localDayKeyFromDate()): AttendanceDay | undefined {
    return db
      .prepare('SELECT * FROM attendance_days WHERE employee_id = ? AND day_key = ?')
      .get(employeeId, dayKey) as AttendanceDay | undefined;
  },

  punchByTemplate(template: string): AttendanceDayView {
    const employee = employees.findByFingerprint(template.trim());
    if (!employee) throw new Error('Fingerprint not recognized');
    return attendance.punchEmployee(employee.id);
  },

  punchEmployee(employeeId: string): AttendanceDayView {
    const employee = employees.getById(employeeId);
    if (!employee || !employee.active) throw new Error('Employee not found or inactive');
    const now = new Date();
    const dayKey = localDayKeyFromDate(now);
    const iso = now.toISOString();
    const existing = attendance.getTodayForEmployee(employeeId, dayKey);
    if (!existing) {
      const row: AttendanceDay = {
        id: randomUUID(),
        employee_id: employeeId,
        day_key: dayKey,
        check_in_at: iso,
        check_out_at: null,
        created_at: iso,
        updated_at: iso,
      };
      db.prepare(`
        INSERT INTO attendance_days (
          id, employee_id, day_key, check_in_at, check_out_at, created_at, updated_at
        ) VALUES (
          @id, @employee_id, @day_key, @check_in_at, @check_out_at, @created_at, @updated_at
        )
      `).run(row);
      return {
        ...row,
        employee_name: employee.name,
        worked_minutes: 0,
      };
    }
    if (!existing.check_out_at) {
      db.prepare(`
        UPDATE attendance_days SET check_out_at = ?, updated_at = ? WHERE id = ?
      `).run(iso, iso, existing.id);
      const updated = { ...existing, check_out_at: iso, updated_at: iso };
      return {
        ...updated,
        employee_name: employee.name,
        worked_minutes: workedMinutes(updated.check_in_at, updated.check_out_at),
      };
    }
    throw new Error(`${employee.name} already completed check-in and check-out for today`);
  },

  summaryForEmployee(employeeId: string, fromDay: string, toDay: string): {
    total_minutes: number;
    days_worked: number;
    days: AttendanceDayView[];
  } {
    const days = attendance.listByRange(fromDay, toDay, employeeId);
    const complete = days.filter((d) => d.worked_minutes > 0);
    return {
      total_minutes: complete.reduce((sum, d) => sum + d.worked_minutes, 0),
      days_worked: complete.length,
      days,
    };
  },
};

export const salarySlips = {
  list(employeeId?: string): SalarySlipView[] {
    const rows = (
      employeeId
        ? db
            .prepare(
              `SELECT s.*, e.name AS employee_name, e.phone AS employee_phone, e.job_title AS employee_job_title
               FROM salary_slips s JOIN employees e ON e.id = s.employee_id
               WHERE s.employee_id = ?
               ORDER BY s.generated_at DESC`,
            )
            .all(employeeId)
        : db
            .prepare(
              `SELECT s.*, e.name AS employee_name, e.phone AS employee_phone, e.job_title AS employee_job_title
               FROM salary_slips s JOIN employees e ON e.id = s.employee_id
               ORDER BY s.generated_at DESC`,
            )
            .all()
    ) as SalarySlipView[];
    return rows;
  },

  generate(input: {
    employee_id: string;
    from_date: string;
    to_date: string;
    hourly_rate_cents: number;
    generated_by_user_id?: string | null;
  }): SalarySlipView {
    const employee = employees.getById(input.employee_id);
    if (!employee) throw new Error('Employee not found');
    if (input.hourly_rate_cents < 0) throw new Error('Hourly rate must be zero or more');
    const summary = attendance.summaryForEmployee(input.employee_id, input.from_date, input.to_date);
    const gross = Math.round((summary.total_minutes / 60) * input.hourly_rate_cents);
    const row: SalarySlip = {
      id: randomUUID(),
      employee_id: input.employee_id,
      from_date: input.from_date,
      to_date: input.to_date,
      hourly_rate_cents: input.hourly_rate_cents,
      total_minutes: summary.total_minutes,
      days_worked: summary.days_worked,
      gross_cents: gross,
      generated_at: new Date().toISOString(),
      generated_by_user_id: input.generated_by_user_id ?? null,
    };
    db.prepare(`
      INSERT INTO salary_slips (
        id, employee_id, from_date, to_date, hourly_rate_cents, total_minutes, days_worked, gross_cents,
        generated_at, generated_by_user_id
      ) VALUES (
        @id, @employee_id, @from_date, @to_date, @hourly_rate_cents, @total_minutes, @days_worked, @gross_cents,
        @generated_at, @generated_by_user_id
      )
    `).run(row);
    return {
      ...row,
      employee_name: employee.name,
      employee_phone: employee.phone,
      employee_job_title: employee.job_title,
    };
  },
};

function parseVariants(raw: string | null | undefined): Array<{ id: string; name: string; price_cents: number }> {
  if (!raw) return [];
  try {
    const parsed = JSON.parse(raw) as unknown;
    if (!Array.isArray(parsed)) return [];
    return parsed
      .filter((v): v is { id: string; name: string; price_cents: number } =>
        !!v && typeof v === 'object' && typeof (v as { id?: unknown }).id === 'string',
      )
      .map((v) => ({
        id: String(v.id),
        name: String((v as { name?: unknown }).name ?? ''),
        price_cents: Number((v as { price_cents?: unknown }).price_cents ?? 0),
      }));
  } catch {
    return [];
  }
}

export const ingredients = {
  list(includeInactive = false): Ingredient[] {
    if (includeInactive) {
      return db.prepare('SELECT * FROM ingredients ORDER BY name COLLATE NOCASE').all() as Ingredient[];
    }
    return db
      .prepare('SELECT * FROM ingredients WHERE active = 1 ORDER BY name COLLATE NOCASE')
      .all() as Ingredient[];
  },

  getById(id: string): Ingredient | undefined {
    return getExisting<Ingredient>('ingredients', id);
  },

  getByName(name: string): Ingredient | undefined {
    return db
      .prepare('SELECT * FROM ingredients WHERE lower(name) = lower(?)')
      .get(name.trim()) as Ingredient | undefined;
  },

  upsert(input: {
    id?: string;
    name: string;
    unit: IngredientUnit;
    stock_qty?: number;
    low_stock_qty?: number;
    active?: number;
  }): Ingredient {
    const now = new Date().toISOString();
    const id = input.id?.trim() || randomUUID();
    const existing = ingredients.getById(id);
    const row = {
      id,
      name: input.name.trim(),
      unit: input.unit,
      stock_qty: input.stock_qty ?? existing?.stock_qty ?? 0,
      low_stock_qty: input.low_stock_qty ?? existing?.low_stock_qty ?? 0,
      active: input.active === 0 ? 0 : 1,
      updated_at: now,
    };
    if (existing) {
      db.prepare(`
        UPDATE ingredients
        SET name = @name, unit = @unit, stock_qty = @stock_qty, low_stock_qty = @low_stock_qty,
            active = @active, updated_at = @updated_at
        WHERE id = @id
      `).run(row);
    } else {
      db.prepare(`
        INSERT INTO ingredients (id, name, unit, stock_qty, low_stock_qty, active, updated_at)
        VALUES (@id, @name, @unit, @stock_qty, @low_stock_qty, @active, @updated_at)
      `).run(row);
    }
    return ingredients.getById(id)!;
  },

  applyDelta(id: string, delta: number): Ingredient | undefined {
    const now = new Date().toISOString();
    // Never allow ingredient stock below zero (oversell clamps at 0).
    db.prepare(`
      UPDATE ingredients SET stock_qty = MAX(0, stock_qty + @delta), updated_at = @now WHERE id = @id
    `).run({ id, delta, now });
    return ingredients.getById(id);
  },

  setQty(id: string, stockQty: number): Ingredient | undefined {
    const now = new Date().toISOString();
    db.prepare(`
      UPDATE ingredients SET stock_qty = @stock_qty, updated_at = @now WHERE id = @id
    `).run({ id, stock_qty: stockQty, now });
    return ingredients.getById(id);
  },
};

export const ingredientMovements = {
  insertIdempotent(movement: IngredientMovement): { row: IngredientMovement; inserted: boolean } {
    const existing = getExisting<IngredientMovement>('ingredient_movements', movement.id);
    if (existing) return { row: existing, inserted: false };
    db.prepare(`
      INSERT INTO ingredient_movements (id, ingredient_id, delta, reason, order_id, note, created_at)
      VALUES (@id, @ingredient_id, @delta, @reason, @order_id, @note, @created_at)
    `).run({
      ...movement,
      order_id: movement.order_id ?? null,
      note: movement.note ?? null,
    });
    return { row: getExisting<IngredientMovement>('ingredient_movements', movement.id)!, inserted: true };
  },

  listRecent(limit = 50): IngredientMovement[] {
    return db
      .prepare('SELECT * FROM ingredient_movements ORDER BY created_at DESC LIMIT ?')
      .all(limit) as IngredientMovement[];
  },
};

function hydrateRecipe(recipe: Recipe): RecipeView {
  const lines = db
    .prepare(
      `SELECT rl.*, i.name AS ingredient_name, i.unit AS ingredient_unit
       FROM recipe_lines rl
       LEFT JOIN ingredients i ON i.id = rl.ingredient_id
       WHERE rl.recipe_id = ?
       ORDER BY i.name COLLATE NOCASE`,
    )
    .all(recipe.id) as RecipeLineView[];
  return { ...recipe, lines };
}

export const recipes = {
  listByProduct(productId: string): RecipeView[] {
    const rows = db
      .prepare('SELECT * FROM recipes WHERE product_id = ? ORDER BY variant_id IS NOT NULL, variant_id')
      .all(productId) as Recipe[];
    return rows.map(hydrateRecipe);
  },

  listAll(): RecipeView[] {
    const rows = db.prepare('SELECT * FROM recipes ORDER BY product_id, variant_id').all() as Recipe[];
    return rows.map(hydrateRecipe);
  },

  getById(id: string): RecipeView | undefined {
    const row = getExisting<Recipe>('recipes', id);
    return row ? hydrateRecipe(row) : undefined;
  },

  /**
   * Resolve recipe for a sold line: prefer variant match by name→id, else product fallback (null variant).
   */
  resolveForSale(productId: string, variantName?: string | null): RecipeView | undefined {
    const all = recipes.listByProduct(productId);
    if (all.length === 0) return undefined;
    const product = products.getById(productId);
    const variants = parseVariants(product?.variants);
    if (variantName && variantName.trim()) {
      const match = variants.find((v) => v.name === variantName.trim());
      if (match) {
        const byVariant = all.find((r) => r.variant_id === match.id);
        if (byVariant && byVariant.lines.length > 0) return byVariant;
      }
    }
    const fallback = all.find((r) => r.variant_id == null || r.variant_id === '');
    if (fallback && fallback.lines.length > 0) return fallback;
    return undefined;
  },

  /** Replace all recipes for a product with the given set. */
  replaceForProduct(
    productId: string,
    defs: Array<{
      variant_id?: string | null;
      lines: Array<{ ingredient_id: string; qty: number }>;
    }>,
  ): RecipeView[] {
    db.prepare('DELETE FROM recipe_lines WHERE recipe_id IN (SELECT id FROM recipes WHERE product_id = ?)').run(
      productId,
    );
    db.prepare('DELETE FROM recipes WHERE product_id = ?').run(productId);
    const now = new Date().toISOString();
    for (const def of defs) {
      const lines = def.lines.filter((l) => l.qty > 0 && l.ingredient_id);
      if (lines.length === 0) continue;
      const recipeId = randomUUID();
      db.prepare(`
        INSERT INTO recipes (id, product_id, variant_id, updated_at)
        VALUES (@id, @product_id, @variant_id, @updated_at)
      `).run({
        id: recipeId,
        product_id: productId,
        variant_id: def.variant_id?.trim() || null,
        updated_at: now,
      });
      for (const line of lines) {
        db.prepare(`
          INSERT INTO recipe_lines (id, recipe_id, ingredient_id, qty)
          VALUES (@id, @recipe_id, @ingredient_id, @qty)
        `).run({
          id: randomUUID(),
          recipe_id: recipeId,
          ingredient_id: line.ingredient_id,
          qty: line.qty,
        });
      }
    }
    return recipes.listByProduct(productId);
  },
};

export function withTransaction<T>(fn: () => T): T {
  return db.transaction(fn)();
}

export { bcrypt };
