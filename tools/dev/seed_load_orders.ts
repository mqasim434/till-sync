#!/usr/bin/env npx tsx
/**
 * Insert a large batch of orders for performance testing.
 *
 * Usage (repo root):
 *   npx tsx tools/dev/seed_load_orders.ts
 *   npx tsx tools/dev/seed_load_orders.ts --count 500
 *   npx tsx tools/dev/seed_load_orders.ts --db path/to/tillsync.sqlite
 *
 * Spreads orders over ~60 days (heavier in the last 14) so sync + local
 * watchOrders both see meaningful volume. Restart the host after seeding,
 * then reconnect admin/waiter so catch-up pulls the recent window.
 */
import { randomUUID } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

function argValue(flag: string): string | undefined {
  const i = process.argv.indexOf(flag);
  if (i === -1) return undefined;
  return process.argv[i + 1];
}

const count = Math.max(1, Number(argValue('--count') ?? 500) || 500);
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
  if (!fs.existsSync(dbPath)) {
    throw new Error(`DB not found: ${dbPath} — run seed_demo.ts first`);
  }

  const {
    diningTables,
    orderItems,
    orders,
    products,
    users,
  } = await import('../../server/src/core/db');
  const { db } = await import('../../server/src/core/db/connection');

  const productRows = products.list().filter((p) => p.available !== 0 && p.deleted !== 1);
  if (productRows.length === 0) {
    throw new Error('No products in DB — run: npx tsx tools/dev/seed_demo.ts');
  }

  const waiter =
    users.list().find((u) => u.role === 'waiter' && u.active !== 0) ??
    users.list().find((u) => u.role === 'admin');
  if (!waiter) throw new Error('No waiter/admin user to place orders');

  const tables = diningTables.list().filter((t) => t.active !== 0);
  if (tables.length === 0) throw new Error('No dining tables — run seed_demo.ts');

  const before = (
    db.prepare(`SELECT COUNT(*) AS c FROM orders`).get() as { c: number }
  ).c;

  console.log(`Seeding ${count} load-test orders…`);
  console.log(`  DB: ${dbPath}`);
  console.log(`  Products: ${productRows.length}, tables: ${tables.length}`);
  console.log(`  Placer: ${waiter.name}`);

  const kitchenStatuses = ['queued', 'preparing', 'ready', 'served'] as const;
  const orderTypes = ['dine_in', 'takeaway', 'delivery'] as const;

  const insertTx = db.transaction(() => {
    for (let i = 0; i < count; i++) {
      // Bias toward the last 14 days (local retain / sync window).
      const recent = i < Math.floor(count * 0.7);
      const dayOffset = recent
        ? Math.floor(Math.random() * 14)
        : 14 + Math.floor(Math.random() * 46);
      const created = new Date();
      created.setHours(10 + (i % 12), i % 60, i % 60, 0);
      created.setDate(created.getDate() - dayOffset);

      const lineCount = 1 + (i % 4);
      const lines: Array<{ product: (typeof productRows)[0]; qty: number }> = [];
      let total = 0;
      for (let L = 0; L < lineCount; L++) {
        const product = productRows[(i + L * 7) % productRows.length]!;
        const qty = 1 + ((i + L) % 3);
        lines.push({ product, qty });
        total += product.price_cents * qty;
      }

      const table = tables[i % tables.length]!;
      const kitchen = kitchenStatuses[i % kitchenStatuses.length]!;
      const paid = kitchen === 'served' || i % 5 === 0;
      const orderId = randomUUID();
      const createdIso = created.toISOString();

      orders.insertIdempotent({
        id: orderId,
        placed_by_user_id: waiter.id,
        table_number: table.name,
        table_id: table.id,
        status: i % 37 === 0 ? 'cancelled' : 'placed',
        total_cents: total,
        service_charge_cents: i % 11 === 0 ? 5000 : 0,
        note: i % 9 === 0 ? `Load test #${i + 1}` : null,
        created_at: createdIso,
        cancelled_at: i % 37 === 0 ? createdIso : null,
        cancelled_by_user_id: i % 37 === 0 ? waiter.id : null,
        printed_at: paid || kitchen !== 'queued' ? createdIso : null,
        synced_at: createdIso,
        source: 'tablet',
        order_type: orderTypes[i % orderTypes.length]!,
        payment_status: paid ? 'paid' : 'unpaid',
        paid_at: paid ? createdIso : null,
      });

      for (const line of lines) {
        orderItems.insertIdempotent({
          id: randomUUID(),
          order_id: orderId,
          product_id: line.product.id,
          qty: line.qty,
          unit_price_cents: line.product.price_cents,
          variant_name: null,
        });
      }

      if (kitchen !== 'queued') {
        db.prepare(
          `UPDATE orders SET kitchen_status = ?, kitchen_started_at = ?, kitchen_ready_at = ?, kitchen_served_at = ?
           WHERE id = ?`,
        ).run(
          kitchen,
          createdIso,
          kitchen === 'ready' || kitchen === 'served' ? createdIso : null,
          kitchen === 'served' ? createdIso : null,
          orderId,
        );
      }
    }
  });

  insertTx();

  const after = (
    db.prepare(`SELECT COUNT(*) AS c FROM orders`).get() as { c: number }
  ).c;
  const recent = (
    db
      .prepare(
        `SELECT COUNT(*) AS c FROM orders
         WHERE day_key >= date('now', 'localtime', '-14 days')`,
      )
      .get() as { c: number }
  ).c;

  console.log('Done.');
  console.log(`  Orders before: ${before}`);
  console.log(`  Orders after:  ${after} (+${after - before})`);
  console.log(`  In last 14 days (approx): ${recent}`);
  console.log('Restart the host, then reconnect the apps so they sync.');
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
