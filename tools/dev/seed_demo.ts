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
    restaurant_name: 'Lahore Spice House',
    contact_phone: '0300 0000000',
    address: 'Main Boulevard, Gulberg, Lahore',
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

  const ensureCat = (name: string, station: string) =>
    categories.getByName(name) ?? categories.insert(name, station);

  const catStarters = ensureCat('Starters', 'kitchen');
  const catBbq = ensureCat('BBQ & Grill', 'grill');
  const catKarahi = ensureCat('Karahi & Curries', 'karahi');
  const catBiryani = ensureCat('Biryani & Rice', 'rice');
  const catBreads = ensureCat('Tandoor Breads', 'tandoor');
  const catChinese = ensureCat('Desi Chinese', 'wok');
  const catSeafood = ensureCat('Seafood', 'grill');
  const catSides = ensureCat('Sides & Extras', 'kitchen');
  const catDrinks = ensureCat('Beverages', 'bar');
  const catDessert = ensureCat('Desserts', 'pastry');

  // price = paisa (Rs × 100). 50 Pakistani restaurant favourites.
  const menu: Array<{
    name: string;
    price: number;
    category: string;
    stock: number;
    description?: string;
  }> = [
    // Starters (5)
    { name: 'Chicken Pakora', price: 45000, category: catStarters.name, stock: 60, description: 'Crispy spiced chicken fritters' },
    { name: 'Vegetable Samosa (2 pcs)', price: 18000, category: catStarters.name, stock: 80 },
    { name: 'Chicken Spring Roll (2 pcs)', price: 32000, category: catStarters.name, stock: 50 },
    { name: 'Dahi Bhalla', price: 35000, category: catStarters.name, stock: 40 },
    { name: 'Chaat Plate', price: 40000, category: catStarters.name, stock: 45, description: 'Papri chaat with chutneys' },

    // BBQ & Grill (8)
    { name: 'Chicken Tikka (4 pcs)', price: 65000, category: catBbq.name, stock: 50 },
    { name: 'Malai Boti (6 pcs)', price: 72000, category: catBbq.name, stock: 45 },
    { name: 'Beef Seekh Kebab (4 pcs)', price: 58000, category: catBbq.name, stock: 50 },
    { name: 'Chicken Seekh Kebab (4 pcs)', price: 52000, category: catBbq.name, stock: 50 },
    { name: 'Gola Kebab (4 pcs)', price: 68000, category: catBbq.name, stock: 40 },
    { name: 'Chicken Bihari Boti', price: 78000, category: catBbq.name, stock: 40 },
    { name: 'Mutton Chops (4 pcs)', price: 125000, category: catBbq.name, stock: 30 },
    { name: 'BBQ Mixed Grill Platter', price: 189000, category: catBbq.name, stock: 25, description: 'Tikka, boti, seekh & wings' },

    // Karahi & Curries (8)
    { name: 'Chicken Karahi (full)', price: 165000, category: catKarahi.name, stock: 35 },
    { name: 'Chicken Karahi (half)', price: 90000, category: catKarahi.name, stock: 40 },
    { name: 'Mutton Karahi (full)', price: 245000, category: catKarahi.name, stock: 25 },
    { name: 'Mutton Karahi (half)', price: 135000, category: catKarahi.name, stock: 30 },
    { name: 'Chicken Handi', price: 145000, category: catKarahi.name, stock: 35 },
    { name: 'Butter Chicken', price: 98000, category: catKarahi.name, stock: 40 },
    { name: 'Chicken White Karahi', price: 155000, category: catKarahi.name, stock: 30 },
    { name: 'Dal Mash Special', price: 55000, category: catKarahi.name, stock: 45 },

    // Biryani & Rice (6)
    { name: 'Chicken Biryani', price: 48000, category: catBiryani.name, stock: 70 },
    { name: 'Beef Biryani', price: 55000, category: catBiryani.name, stock: 60 },
    { name: 'Mutton Biryani', price: 72000, category: catBiryani.name, stock: 45 },
    { name: 'Vegetable Biryani', price: 38000, category: catBiryani.name, stock: 50 },
    { name: 'Chicken Pulao', price: 42000, category: catBiryani.name, stock: 55 },
    { name: 'Plain Rice', price: 18000, category: catBiryani.name, stock: 80 },

    // Tandoor Breads (5)
    { name: 'Plain Naan', price: 5000, category: catBreads.name, stock: 120 },
    { name: 'Garlic Naan', price: 8000, category: catBreads.name, stock: 100 },
    { name: 'Rogni Naan', price: 7000, category: catBreads.name, stock: 100 },
    { name: 'Tandoori Roti', price: 4000, category: catBreads.name, stock: 120 },
    { name: 'Kashmiri Naan', price: 12000, category: catBreads.name, stock: 60 },

    // Desi Chinese (5)
    { name: 'Chicken Chow Mein', price: 55000, category: catChinese.name, stock: 45 },
    { name: 'Chicken Manchurian', price: 62000, category: catChinese.name, stock: 40 },
    { name: 'Chicken Chilli Dry', price: 68000, category: catChinese.name, stock: 40 },
    { name: 'Vegetable Fried Rice', price: 42000, category: catChinese.name, stock: 50 },
    { name: 'Chicken Corn Soup', price: 35000, category: catChinese.name, stock: 55 },

    // Seafood (3)
    { name: 'Fish Tikka (4 pcs)', price: 85000, category: catSeafood.name, stock: 30 },
    { name: 'Masala Fish Fry', price: 95000, category: catSeafood.name, stock: 25 },
    { name: 'Prawn Karahi', price: 175000, category: catSeafood.name, stock: 20 },

    // Sides & Extras (3)
    { name: 'Raita', price: 12000, category: catSides.name, stock: 80 },
    { name: 'Fresh Salad', price: 15000, category: catSides.name, stock: 70 },
    { name: 'Mint Chutney', price: 8000, category: catSides.name, stock: 90 },

    // Beverages (5)
    { name: 'Fresh Lime Soda', price: 18000, category: catDrinks.name, stock: 90 },
    { name: 'Kashmiri Chai', price: 15000, category: catDrinks.name, stock: 70 },
    { name: 'Lassi (sweet)', price: 22000, category: catDrinks.name, stock: 60 },
    { name: 'Lassi (salty)', price: 22000, category: catDrinks.name, stock: 60 },
    { name: 'Soft Drink (regular)', price: 10000, category: catDrinks.name, stock: 100 },

    // Desserts (2) — total 50
    { name: 'Gulab Jamun (2 pcs)', price: 25000, category: catDessert.name, stock: 50 },
    { name: 'Kheer', price: 28000, category: catDessert.name, stock: 40 },
  ];

  if (menu.length !== 50) {
    throw new Error(`Expected 50 menu items, got ${menu.length}`);
  }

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
      description: item.description ?? null,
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
