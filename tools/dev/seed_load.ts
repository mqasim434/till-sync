#!/usr/bin/env npx tsx
/**
 * Comprehensive load / stress seed for TillSync host DB.
 * Covers menu, floor plan, staff, inventory, expenses, attendance, salaries,
 * and a large mixed order history (all order types + kitchen/payment states).
 *
 * Usage (repo root):
 *   npx tsx tools/dev/seed_load.ts
 *   npx tsx tools/dev/seed_load.ts --orders 5000
 *   npx tsx tools/dev/seed_load.ts --orders 2000 --expenses 180 --attendance-days 60
 *   npx tsx tools/dev/seed_load.ts --db path/to/tillsync.sqlite
 *   npx tsx tools/dev/seed_load.ts --skip-demo   # only if menu/tables already exist
 *
 * Dev / QA only — do not ship this data with production installs.
 */
import { spawnSync } from 'node:child_process';
import { randomUUID as uuid } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

function argValue(flag: string): string | undefined {
  const i = process.argv.indexOf(flag);
  if (i === -1) return undefined;
  return process.argv[i + 1];
}

const ordersCount = Math.max(0, Number(argValue('--orders') ?? 2000) || 2000);
const expensesCount = Math.max(0, Number(argValue('--expenses') ?? 120) || 120);
const attendanceDays = Math.max(0, Number(argValue('--attendance-days') ?? 45) || 45);
const skipDemo = process.argv.includes('--skip-demo');
const dbArg = argValue('--db');

if (dbArg) {
  process.env.TILLSYNC_DB_PATH = path.resolve(dbArg);
} else if (!process.env.TILLSYNC_DB_PATH) {
  process.env.TILLSYNC_DB_PATH = path.resolve(process.cwd(), 'server/data/tillsync.sqlite');
}

process.env.NODE_ENV = process.env.NODE_ENV ?? 'development';
process.env.TILLSYNC_MODULES =
  process.env.TILLSYNC_MODULES ??
  'core,waiter,tables,kitchen,hall_display,inventory,staff,expenses,reports';
process.env.TILLSYNC_DISABLE_PRINT = '1';

const CUSTOMER_NAMES = [
  'Ayesha Khan',
  'Bilal Ahmed',
  'Fatima Noor',
  'Hassan Raza',
  'Sana Malik',
  'Usman Ali',
  'Zainab Iqbal',
  'Omar Sheikh',
  'Maryam Tariq',
  'Hamza Qureshi',
  'Nida Farooq',
  'Saad Mehmood',
];

function dayKey(d: Date): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function runDemoSeed(dbPath: string): void {
  const script = path.resolve(process.cwd(), 'tools/dev/seed_demo.ts');
  console.log('Running foundation seed (seed_demo.ts)…');
  const result = spawnSync(
    process.platform === 'win32' ? 'npx.cmd' : 'npx',
    ['tsx', script, '--db', dbPath],
    {
      cwd: process.cwd(),
      env: process.env,
      stdio: 'inherit',
      shell: true,
    },
  );
  if (result.status !== 0) {
    throw new Error(`seed_demo.ts failed with exit ${result.status}`);
  }
}

async function main(): Promise<void> {
  const dbPath = process.env.TILLSYNC_DB_PATH!;
  fs.mkdirSync(path.dirname(dbPath), { recursive: true });

  if (!skipDemo) {
    runDemoSeed(dbPath);
  } else if (!fs.existsSync(dbPath)) {
    throw new Error(`DB not found: ${dbPath}`);
  }

  const {
    categories,
    diningTables,
    employees,
    halls,
    orderItems,
    orders,
    products,
    seedAdminIfEmpty,
    settings,
    stockMovements,
    users,
  } = await import('../../server/src/core/db');
  const { db } = await import('../../server/src/core/db/connection');
  const { expenseCategories, expenses } = await import('../../server/src/modules/expenses/db');
  const { ingredients, ingredientMovements, recipes } = await import(
    '../../server/src/modules/inventory/db'
  );
  const { salarySlips } = await import('../../server/src/modules/staff/db');

  seedAdminIfEmpty();

  settings.set({
    restaurant_name: settings.get().restaurant_name || 'Lahore Spice House',
    contact_phone: settings.get().contact_phone || '0300 0000000',
    address: settings.get().address || 'Main Boulevard, Gulberg, Lahore',
    currency: 'PKR',
    hall_display_message: 'Please collect your order when ready',
    hall_display_show_minutes: 15,
  });

  // --- Staff PIN users (all roles) ---
  const ensureUser = (name: string, pin: string, role: 'admin' | 'waiter' | 'kitchen') => {
    const existing = users.list().find((u) => u.name === name);
    if (existing) return existing;
    return users.insert({ name, pin, role });
  };
  const admin =
    users.list().find((u) => u.role === 'admin') ?? ensureUser('Admin', '1234', 'admin');
  const waiter = ensureUser('Ayesha', '2222', 'waiter');
  ensureUser('Farah', '2223', 'waiter');
  ensureUser('Karim', '3333', 'kitchen');
  ensureUser('Imran', '3334', 'kitchen');
  // Inactive waiter for reactivate / 409 UX testing
  if (!users.list().some((u) => u.name === 'Old Waiter')) {
    const inactive = users.insert({ name: 'Old Waiter', pin: '9999', role: 'waiter' });
    users.update(inactive.id, { active: 0 });
  }

  // --- Extra halls / tables for floor-plan stress ---
  const ensureHall = (name: string) => halls.list().find((h) => h.name === name) ?? halls.insert(name);
  const ensureTable = (hallId: string, name: string) => {
    const existing = diningTables.list().find((t) => t.hall_id === hallId && t.name === name);
    if (existing) return existing;
    return diningTables.insert(hallId, name);
  };

  const mainHall = ensureHall('Main Hall');
  const patio = ensureHall('Patio');
  const privateRoom = ensureHall('Private Dining');
  const rooftop = ensureHall('Rooftop');

  for (let i = 1; i <= 12; i++) ensureTable(mainHall.id, `T${i}`);
  for (let i = 1; i <= 6; i++) ensureTable(patio.id, `P${i}`);
  for (let i = 1; i <= 4; i++) ensureTable(privateRoom.id, `PR${i}`);
  for (let i = 1; i <= 8; i++) ensureTable(rooftop.id, `R${i}`);

  const tableRows = diningTables.list().filter((t) => t.active !== 0);

  // --- Product variants + a few load-only SKUs ---
  const nowIso = new Date().toISOString();
  const variantMenu = [
    {
      name: 'Chicken Karahi Combo',
      price: 210000,
      category: 'Karahi & Curries',
      variants: [
        { id: uuid(), name: 'Half', price_cents: 120000 },
        { id: uuid(), name: 'Full', price_cents: 210000 },
      ],
    },
    {
      name: 'Soft Drink (can)',
      price: 12000,
      category: 'Beverages',
      variants: [
        { id: uuid(), name: 'Coke', price_cents: 12000 },
        { id: uuid(), name: 'Sprite', price_cents: 12000 },
        { id: uuid(), name: 'Fanta', price_cents: 12000 },
      ],
    },
  ];

  for (const item of variantMenu) {
    if (products.list().some((p) => p.name === item.name)) continue;
    categories.getByName(item.category) ?? categories.insert(item.category, 'kitchen');
    products.upsert({
      id: uuid(),
      name: item.name,
      sku: null,
      price_cents: item.price,
      stock_qty: 80,
      category: item.category,
      description: 'Load-test item with variants',
      image_url: null,
      available: 1,
      track_qty: 1,
      variants: JSON.stringify(item.variants),
      updated_at: nowIso,
    });
  }

  // Unavailable / deleted-ish product edge cases
  if (!products.list().some((p) => p.name === 'Seasonal Special (off menu)')) {
    products.upsert({
      id: uuid(),
      name: 'Seasonal Special (off menu)',
      sku: 'OFF-1',
      price_cents: 99900,
      stock_qty: 0,
      category: 'Starters',
      description: 'Unavailable for stress UI',
      image_url: null,
      available: 0,
      track_qty: 1,
      variants: null,
      updated_at: nowIso,
    });
  }

  const productRows = products.list().filter((p) => p.available !== 0 && (p as { deleted?: number }).deleted !== 1);
  if (productRows.length === 0) {
    throw new Error('No products — run without --skip-demo');
  }

  // --- Inventory: ingredients, recipes, movements ---
  const ingredientDefs: Array<{ name: string; unit: 'g' | 'ml' | 'pcs'; stock: number; low: number }> = [
    { name: 'Chicken (raw)', unit: 'g', stock: 50000, low: 5000 },
    { name: 'Mutton (raw)', unit: 'g', stock: 20000, low: 3000 },
    { name: 'Basmati Rice', unit: 'g', stock: 80000, low: 10000 },
    { name: 'Cooking Oil', unit: 'ml', stock: 40000, low: 5000 },
    { name: 'Tomato', unit: 'g', stock: 15000, low: 2000 },
    { name: 'Onion', unit: 'g', stock: 18000, low: 2000 },
    { name: 'Garlic Paste', unit: 'g', stock: 4000, low: 500 },
    { name: 'Ginger Paste', unit: 'g', stock: 4000, low: 500 },
    { name: 'Yogurt', unit: 'ml', stock: 12000, low: 1500 },
    { name: 'Naan Dough Ball', unit: 'pcs', stock: 400, low: 40 },
    { name: 'Soft Drink Can', unit: 'pcs', stock: 240, low: 24 },
    { name: 'Charcoal', unit: 'g', stock: 10000, low: 1000 },
  ];

  const ingredientByName = new Map<string, string>();
  for (const def of ingredientDefs) {
    const row =
      ingredients.getByName(def.name) ??
      ingredients.upsert({
        name: def.name,
        unit: def.unit,
        stock_qty: def.stock,
        low_stock_qty: def.low,
      });
    ingredientByName.set(def.name, row.id);
  }

  // Low-stock signal
  const charcoalId = ingredientByName.get('Charcoal')!;
  ingredients.setQty(charcoalId, 800);

  const biryani = productRows.find((p) => p.name === 'Chicken Biryani');
  const naan = productRows.find((p) => p.name === 'Plain Naan');
  const tikka = productRows.find((p) => p.name === 'Chicken Tikka (4 pcs)');
  if (biryani) {
    recipes.replaceForProduct(biryani.id, [
      {
        lines: [
          { ingredient_id: ingredientByName.get('Chicken (raw)')!, qty: 180 },
          { ingredient_id: ingredientByName.get('Basmati Rice')!, qty: 220 },
          { ingredient_id: ingredientByName.get('Cooking Oil')!, qty: 30 },
          { ingredient_id: ingredientByName.get('Yogurt')!, qty: 40 },
        ],
      },
    ]);
  }
  if (naan) {
    recipes.replaceForProduct(naan.id, [
      {
        lines: [{ ingredient_id: ingredientByName.get('Naan Dough Ball')!, qty: 1 }],
      },
    ]);
  }
  if (tikka) {
    recipes.replaceForProduct(tikka.id, [
      {
        lines: [
          { ingredient_id: ingredientByName.get('Chicken (raw)')!, qty: 250 },
          { ingredient_id: ingredientByName.get('Yogurt')!, qty: 50 },
          { ingredient_id: ingredientByName.get('Charcoal')!, qty: 40 },
        ],
      },
    ]);
  }

  if (
    (db.prepare(`SELECT COUNT(*) AS c FROM ingredient_movements`).get() as { c: number }).c < 30
  ) {
    const reasons = ['purchase', 'adjustment', 'waste', 'sale'] as const;
    for (let i = 0; i < 40; i++) {
      const names = [...ingredientByName.keys()];
      const name = names[i % names.length]!;
      const id = ingredientByName.get(name)!;
      const delta = i % 4 === 0 ? -(50 + (i % 20)) : 100 + i * 3;
      ingredientMovements.insertIdempotent({
        id: uuid(),
        ingredient_id: id,
        delta,
        reason: reasons[i % reasons.length]!,
        order_id: null,
        note: `Load seed movement #${i + 1}`,
        created_at: new Date(Date.now() - i * 3_600_000).toISOString(),
      });
      ingredients.applyDelta(id, delta);
    }
  }

  if ((db.prepare(`SELECT COUNT(*) AS c FROM stock_movements`).get() as { c: number }).c < 40) {
    for (let i = 0; i < 60; i++) {
      const product = productRows[i % productRows.length]!;
      const delta = i % 3 === 0 ? -(1 + (i % 4)) : 5 + (i % 10);
      stockMovements.insertIdempotent({
        id: uuid(),
        product_id: product.id,
        delta,
        reason: i % 3 === 0 ? 'sale' : 'restock',
        order_id: null,
        created_at: new Date(Date.now() - i * 2_700_000).toISOString(),
      });
      db.prepare(
        `UPDATE products SET stock_qty = MAX(0, stock_qty + ?), updated_at = ? WHERE id = ?`,
      ).run(delta, new Date().toISOString(), product.id);
    }
  }

  // --- HR employees, attendance, salary slips ---
  const staffRoster = [
    { name: 'Bilal Khan', phone: '03001112222', job_title: 'Server', rate: 35000 },
    { name: 'Sana Ali', phone: '03003334444', job_title: 'Cashier', rate: 40000 },
    { name: 'Rashid Mehmood', phone: '03005556666', job_title: 'Grill Cook', rate: 45000 },
    { name: 'Nadia Akram', phone: '03007778888', job_title: 'Host', rate: 32000 },
    { name: 'Tariq Javed', phone: '03009990000', job_title: 'Manager', rate: 60000 },
  ];
  for (const s of staffRoster) {
    if (!employees.list().some((e) => e.name === s.name)) {
      employees.create({
        name: s.name,
        phone: s.phone,
        email: null,
        job_title: s.job_title,
        joining_date: '2025-01-15',
        notes: 'Load-test staff',
      });
    }
  }
  const employeeRows = employees.list();

  // Direct attendance rows (faster than punch API, covers history)
  const existingAttendance = (
    db.prepare(`SELECT COUNT(*) AS c FROM attendance_days`).get() as { c: number }
  ).c;
  if (existingAttendance < employeeRows.length * Math.min(attendanceDays, 10)) {
    console.log(`Seeding attendance for ${attendanceDays} days × ${employeeRows.length} staff…`);
    const insertAtt = db.prepare(`
      INSERT OR IGNORE INTO attendance_days (
        id, employee_id, day_key, check_in_at, check_out_at, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?)
    `);
    const attTx = db.transaction(() => {
      for (let d = attendanceDays; d >= 1; d--) {
        const day = new Date();
        day.setHours(0, 0, 0, 0);
        day.setDate(day.getDate() - d);
        // Skip some Fridays randomly for realism
        if (day.getDay() === 5 && d % 3 === 0) continue;
        const key = dayKey(day);
        for (let ei = 0; ei < employeeRows.length; ei++) {
          const emp = employeeRows[ei]!;
          if ((d + ei) % 11 === 0) continue; // occasional absence
          const checkIn = new Date(day);
          checkIn.setHours(9 + (ei % 2), 5 + ei, 0, 0);
          const checkOut = new Date(day);
          checkOut.setHours(17 + (ei % 3), 10 + ei, 0, 0);
          const created = checkIn.toISOString();
          insertAtt.run(
            uuid(),
            emp.id,
            key,
            checkIn.toISOString(),
            checkOut.toISOString(),
            created,
            checkOut.toISOString(),
          );
        }
      }
    });
    attTx();
  }

  if (salarySlips.list().length < employeeRows.length) {
    console.log('Generating salary slips…');
    const to = new Date();
    const from = new Date();
    from.setDate(from.getDate() - 30);
    for (let i = 0; i < employeeRows.length; i++) {
      const emp = employeeRows[i]!;
      const rate = staffRoster.find((s) => s.name === emp.name)?.rate ?? 35000;
      try {
        salarySlips.generate({
          employee_id: emp.id,
          from_date: dayKey(from),
          to_date: dayKey(to),
          hourly_rate_cents: rate,
          generated_by_user_id: admin.id,
        });
      } catch (err) {
        console.warn(`  salary slip skipped for ${emp.name}:`, err);
      }
    }
  }

  // --- Expenses ---
  const expenseCatNames = [
    'Utilities',
    'Supplies',
    'Rent',
    'Marketing',
    'Maintenance',
    'Transport',
    'Misc',
  ];
  for (const name of expenseCatNames) {
    if (!expenseCategories.getByName(name)) expenseCategories.insert(name);
  }
  const expCats = expenseCategories.list();
  const existingExpenses = (
    db.prepare(`SELECT COUNT(*) AS c FROM expenses WHERE deleted = 0`).get() as { c: number }
  ).c;
  if (existingExpenses < expensesCount) {
    const toAdd = expensesCount - existingExpenses;
    console.log(`Seeding ${toAdd} expenses…`);
    for (let i = 0; i < toAdd; i++) {
      const spent = new Date();
      spent.setDate(spent.getDate() - (i % 90));
      spent.setHours(11 + (i % 8), i % 60, 0, 0);
      const cat = expCats[i % expCats.length]!;
      expenses.upsert({
        title: `Load expense #${existingExpenses + i + 1}`,
        description: i % 4 === 0 ? 'Vendor invoice seed' : null,
        category_id: cat.id,
        amount_cents: 150000 + (i % 40) * 25000,
        spent_at: spent.toISOString(),
        created_by_user_id: admin.id,
      });
    }
  }

  // --- Large mixed order history ---
  if (ordersCount > 0) {
    const before = (db.prepare(`SELECT COUNT(*) AS c FROM orders`).get() as { c: number }).c;
    console.log(`Seeding ${ordersCount} load-test orders…`);
    const kitchenStatuses = ['queued', 'preparing', 'ready', 'served'] as const;
    const orderTypes = ['dine_in', 'takeaway', 'delivery'] as const;
    const sources = ['tablet', 'online'] as const;

    const insertTx = db.transaction(() => {
      for (let i = 0; i < ordersCount; i++) {
        const recent = i < Math.floor(ordersCount * 0.7);
        const dayOffset = recent
          ? Math.floor(Math.random() * 14)
          : 14 + Math.floor(Math.random() * 46);
        const created = new Date();
        created.setHours(10 + (i % 12), i % 60, i % 60, 0);
        created.setDate(created.getDate() - dayOffset);

        const lineCount = 1 + (i % 5);
        const lines: Array<{
          product: (typeof productRows)[0];
          qty: number;
          variant: string | null;
          unit: number;
        }> = [];
        let total = 0;
        for (let L = 0; L < lineCount; L++) {
          const product = productRows[(i + L * 7) % productRows.length]!;
          const qty = 1 + ((i + L) % 3);
          let variant: string | null = null;
          let unit = product.price_cents;
          if (product.variants) {
            try {
              const parsed = JSON.parse(product.variants) as Array<{
                name: string;
                price_cents: number;
              }>;
              if (parsed.length > 0) {
                const v = parsed[(i + L) % parsed.length]!;
                variant = v.name;
                unit = v.price_cents;
              }
            } catch {
              /* ignore */
            }
          }
          lines.push({ product, qty, variant, unit });
          total += unit * qty;
        }

        const table = tableRows[i % tableRows.length]!;
        const kitchen = kitchenStatuses[i % kitchenStatuses.length]!;
        const orderType = orderTypes[i % orderTypes.length]!;
        const paid = kitchen === 'served' || i % 5 === 0;
        const cancelled = i % 41 === 0;
        const orderId = uuid();
        const createdIso = created.toISOString();
        const customer =
          orderType === 'dine_in'
            ? i % 3 === 0
              ? CUSTOMER_NAMES[i % CUSTOMER_NAMES.length]!
              : null
            : CUSTOMER_NAMES[i % CUSTOMER_NAMES.length]!;

        orders.insertIdempotent({
          id: orderId,
          placed_by_user_id: waiter.id,
          table_number: orderType === 'dine_in' ? table.name : null,
          table_id: orderType === 'dine_in' ? table.id : null,
          status: cancelled ? 'cancelled' : 'placed',
          total_cents: total,
          service_charge_cents: i % 11 === 0 ? 5000 : 0,
          note: customer,
          created_at: createdIso,
          cancelled_at: cancelled ? createdIso : null,
          cancelled_by_user_id: cancelled ? waiter.id : null,
          printed_at: paid || kitchen !== 'queued' ? createdIso : null,
          synced_at: createdIso,
          source: sources[i % sources.length]!,
          order_type: orderType,
          payment_status: paid && !cancelled ? 'paid' : 'unpaid',
          paid_at: paid && !cancelled ? createdIso : null,
        });

        for (const line of lines) {
          orderItems.insertIdempotent({
            id: uuid(),
            order_id: orderId,
            product_id: line.product.id,
            qty: line.qty,
            unit_price_cents: line.unit,
            variant_name: line.variant,
          });
        }

        if (!cancelled && kitchen !== 'queued') {
          // Use near-now timestamps for today's tickets so hall display
          // (show_minutes window) and kitchen alerts stay visible.
          const recent = dayOffset === 0;
          const startedAt = recent
            ? new Date(Date.now() - (5 + (i % 10)) * 60_000).toISOString()
            : createdIso;
          const readyAt =
            kitchen === 'ready' || kitchen === 'served'
              ? recent
                ? new Date(Date.now() - (1 + (i % 5)) * 60_000).toISOString()
                : createdIso
              : null;
          db.prepare(
            `UPDATE orders SET kitchen_status = ?, kitchen_started_at = ?, kitchen_ready_at = ?, kitchen_served_at = ?
             WHERE id = ?`,
          ).run(
            kitchen,
            startedAt,
            readyAt,
            kitchen === 'served' ? (recent ? new Date().toISOString() : createdIso) : null,
            orderId,
          );
        }
      }
    });
    insertTx();

    const after = (db.prepare(`SELECT COUNT(*) AS c FROM orders`).get() as { c: number }).c;
    console.log(`  Orders: ${before} → ${after} (+${after - before})`);
  }

  const counts = (sql: string) => (db.prepare(sql).get() as { c: number }).c;
  console.log('\nLoad seed complete.');
  console.log(`  DB: ${dbPath}`);
  console.log(`  Users: ${counts('SELECT COUNT(*) AS c FROM users')}`);
  console.log(`  Products: ${counts('SELECT COUNT(*) AS c FROM products')}`);
  console.log(`  Halls / tables: ${counts('SELECT COUNT(*) AS c FROM halls')} / ${counts('SELECT COUNT(*) AS c FROM dining_tables')}`);
  console.log(`  Orders / items: ${counts('SELECT COUNT(*) AS c FROM orders')} / ${counts('SELECT COUNT(*) AS c FROM order_items')}`);
  console.log(`  Ingredients / recipes: ${counts('SELECT COUNT(*) AS c FROM ingredients')} / ${counts('SELECT COUNT(*) AS c FROM recipes')}`);
  console.log(`  Expenses: ${counts('SELECT COUNT(*) AS c FROM expenses WHERE deleted = 0')}`);
  console.log(`  Employees / attendance / slips: ${counts('SELECT COUNT(*) AS c FROM employees')} / ${counts('SELECT COUNT(*) AS c FROM attendance_days')} / ${counts('SELECT COUNT(*) AS c FROM salary_slips')}`);
  console.log('  Logins: Admin/1234 · Ayesha/2222 · Karim/3333');
  console.log('Restart the host, then reconnect apps so clients sync.');
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
