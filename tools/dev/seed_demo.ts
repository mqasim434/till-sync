#!/usr/bin/env npx tsx
/**
 * Fill a TillSync host database with demo menu, halls/tables, staff and a week of orders.
 *
 * Usage (from repo root, with server deps installed):
 *   npx tsx tools/dev/seed_demo.ts
 *   npx tsx tools/dev/seed_demo.ts --db path/to/tillsync.sqlite
 *
 * Safe for demos/screenshots. Does not wipe existing rows unless --reset is passed.
 */
import { randomUUID } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

function argValue(flag: string): string | undefined {
  const i = process.argv.indexOf(flag);
  if (i === -1) return undefined;
  return process.argv[i + 1];
}

const reset = process.argv.includes('--reset');
const dbArg = argValue('--db');
if (dbArg) {
  process.env.TILLSYNC_DB_PATH = path.resolve(dbArg);
} else if (!process.env.TILLSYNC_DB_PATH) {
  process.env.TILLSYNC_DB_PATH = path.resolve(
    process.cwd(),
    'server/data/tillsync.sqlite',
  );
}

process.env.NODE_ENV = process.env.NODE_ENV ?? 'development';
process.env.TILLSYNC_MODULES =
  process.env.TILLSYNC_MODULES ??
  'core,waiter,tables,kitchen,hall_display,inventory,staff,expenses,reports';
process.env.TILLSYNC_DISABLE_PRINT = '1';

async function main(): Promise<void> {
  const dbPath = process.env.TILLSYNC_DB_PATH!;
  fs.mkdirSync(path.dirname(dbPath), { recursive: true });

  const {
    categories,
    diningTables,
    employees,
    halls,
    orderItems,
    orders,
    products,
    settings,
    users,
  } = await import('../../server/src/core/db');
  const { db } = await import('../../server/src/core/db/connection');

  if (reset) {
    console.log('Resetting transactional demo tables…');
    db.exec(`
      PRAGMA foreign_keys = OFF;
      DELETE FROM order_items;
      DELETE FROM orders;
      DELETE FROM products;
      DELETE FROM categories;
      DELETE FROM dining_tables;
      DELETE FROM halls;
      DELETE FROM attendance_days;
      DELETE FROM salary_slips;
      DELETE FROM employees;
      DELETE FROM users WHERE lower(name) != 'admin';
      PRAGMA foreign_keys = ON;
    `);
  }

  settings.set({
    restaurant_name: 'Demo Restaurant',
    contact_phone: '0300 0000000',
    address: 'Main Bazaar',
    currency: 'PKR',
    hall_display_message: 'Please collect your order when ready',
    hall_display_show_minutes: 10,
  });

  const existingWaiter = users.list().find((u) => u.name === 'Ayesha');
  const waiter =
    existingWaiter ??
    users.insert({ name: 'Ayesha', pin: '2222', role: 'waiter' });
  if (!users.list().some((u) => u.name === 'Karim')) {
    users.insert({ name: 'Karim', pin: '3333', role: 'kitchen' });
  }

  if (employees.list().length === 0) {
    employees.create({
      name: 'Bilal Khan',
      phone: '03001112222',
      email: null,
      job_title: 'Server',
      joining_date: '2025-01-15',
      notes: 'Demo staff',
    });
    employees.create({
      name: 'Sana Ali',
      phone: '03003334444',
      email: null,
      job_title: 'Cashier',
      joining_date: '2025-03-01',
      notes: null,
    });
  }

  const catMains = categories.getByName('Mains') ?? categories.insert('Mains', 'grill');
  const catDrinks = categories.getByName('Drinks') ?? categories.insert('Drinks', 'bar');
  const catDessert =
    categories.getByName('Desserts') ?? categories.insert('Desserts', 'pastry');

  const menu: Array<{ name: string; price: number; category: string; stock: number }> = [
    { name: 'Chicken Burger', price: 65000, category: catMains.name, stock: 40 },
    { name: 'Beef Burger', price: 75000, category: catMains.name, stock: 35 },
    { name: 'Caesar Salad', price: 55000, category: catMains.name, stock: 25 },
    { name: 'Truffle Risotto', price: 120000, category: catMains.name, stock: 20 },
    { name: 'House IPA', price: 45000, category: catDrinks.name, stock: 60 },
    { name: 'Fresh Lime', price: 20000, category: catDrinks.name, stock: 80 },
    { name: 'Cheesecake', price: 50000, category: catDessert.name, stock: 18 },
  ];

  const productRows = menu.map((item) => {
    const existing = products.list().find((p) => p.name === item.name);
    if (existing) return existing;
    return products.upsert({
      id: randomUUID(),
      name: item.name,
      sku: null,
      price_cents: item.price,
      stock_qty: item.stock,
      category: item.category,
      description: null,
      image_url: null,
      available: 1,
      track_qty: 1,
      variants: null,
      updated_at: new Date().toISOString(),
    });
  });

  let hall = halls.list().find((h) => h.name === 'Main Hall');
  if (!hall) hall = halls.insert('Main Hall');
  let patio = halls.list().find((h) => h.name === 'Patio');
  if (!patio) patio = halls.insert('Patio');

  const ensureTable = (hallId: string, name: string) => {
    const existing = diningTables.list().find((t) => t.hall_id === hallId && t.name === name);
    if (existing) return existing;
    return diningTables.insert(hallId, name);
  };
  const t1 = ensureTable(hall.id, 'T1');
  const t2 = ensureTable(hall.id, 'T2');
  const t3 = ensureTable(patio.id, 'P1');
  const tables = [t1, t2, t3];

  const existingOrders = (
    db.prepare(`SELECT COUNT(*) AS c FROM orders`).get() as { c: number }
  ).c;
  if (existingOrders < 20) {
    console.log('Seeding a week of demo orders…');
    for (let dayOffset = 6; dayOffset >= 0; dayOffset--) {
      const day = new Date();
      day.setHours(12, 0, 0, 0);
      day.setDate(day.getDate() - dayOffset);
      for (let n = 0; n < 4; n++) {
        const product = productRows[(dayOffset + n) % productRows.length];
        const table = tables[n % tables.length];
        const created = new Date(day.getTime() + n * 45 * 60_000);
        const qty = 1 + (n % 2);
        const total = product.price_cents * qty;
        const orderId = randomUUID();
        const kitchenStatuses = ['queued', 'preparing', 'ready', 'served'] as const;
        const kitchen = kitchenStatuses[n % kitchenStatuses.length];
        orders.insertIdempotent({
          id: orderId,
          placed_by_user_id: waiter.id,
          table_number: table.name,
          table_id: table.id,
          status: 'placed',
          total_cents: total,
          service_charge_cents: 0,
          note: n === 0 ? 'Demo note' : null,
          created_at: created.toISOString(),
          cancelled_at: null,
          cancelled_by_user_id: null,
          printed_at: created.toISOString(),
          synced_at: created.toISOString(),
          source: 'tablet',
          order_type: n % 3 === 0 ? 'takeaway' : 'dine_in',
          payment_status: kitchen === 'served' ? 'paid' : 'unpaid',
          paid_at: kitchen === 'served' ? created.toISOString() : null,
        });
        orderItems.insertIdempotent({
          id: randomUUID(),
          order_id: orderId,
          product_id: product.id,
          qty,
          unit_price_cents: product.price_cents,
          variant_name: null,
        });
        if (kitchen !== 'queued') {
          db.prepare(
            `UPDATE orders SET kitchen_status = ?, kitchen_started_at = ?, kitchen_ready_at = ?, kitchen_served_at = ?
             WHERE id = ?`,
          ).run(
            kitchen,
            created.toISOString(),
            kitchen === 'ready' || kitchen === 'served' ? created.toISOString() : null,
            kitchen === 'served' ? created.toISOString() : null,
            orderId,
          );
        }
      }
    }
  }

  console.log('Demo seed complete.');
  console.log(`  DB: ${dbPath}`);
  console.log(`  Waiter PIN login: Ayesha / 2222`);
  console.log(`  Kitchen PIN login: Karim / 3333`);
  console.log(`  Products: ${products.list().length}, halls: ${halls.list().length}`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
