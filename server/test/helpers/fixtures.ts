import { randomUUID } from 'node:crypto';
import {
  db,
  diningTables,
  expenseCategories,
  halls,
  ingredients,
  products,
  recipes,
  users,
} from '../../src/core/db';

/** Wipe transactional tables between tests (keeps schema). */
export function resetTransactionalData(): void {
  db.exec(`
    PRAGMA foreign_keys = OFF;
    DELETE FROM order_items;
    DELETE FROM stock_movements;
    DELETE FROM ingredient_movements;
    DELETE FROM recipe_lines;
    DELETE FROM recipes;
    DELETE FROM orders;
    DELETE FROM ingredients;
    DELETE FROM products;
    DELETE FROM dining_tables;
    DELETE FROM halls;
    DELETE FROM users;
    DELETE FROM categories;
    DELETE FROM expenses;
    DELETE FROM expense_categories;
    DELETE FROM salary_slips;
    DELETE FROM attendance_days;
    DELETE FROM employees;
    DELETE FROM customers;
    DELETE FROM call_logs;
    DELETE FROM devices;
    DELETE FROM display_sessions;
    DELETE FROM display_pairing_codes;
    PRAGMA foreign_keys = ON;
  `);
  // Re-seed default expense categories after wipe.
  for (const [i, name] of ['Rent', 'Utilities', 'Supplies', 'Wages', 'Other'].entries()) {
    db.prepare(
      `INSERT INTO expense_categories (id, name, sort_order, created_at) VALUES (?, ?, ?, ?)`,
    ).run(randomUUID(), name, i, new Date().toISOString());
  }
}

export function seedExpenseCategory(name?: string) {
  return expenseCategories.insert(name ?? `Cat-${randomUUID().slice(0, 6)}`);
}

export function seedUser(opts?: { name?: string; role?: 'admin' | 'waiter' | 'kitchen' }): {
  id: string;
  name: string;
} {
  const created = users.insert({
    name: opts?.name ?? `User-${randomUUID().slice(0, 8)}`,
    pin: '1234',
    role: opts?.role ?? 'waiter',
  });
  return { id: created.id, name: created.name };
}

export function seedTrackedProduct(opts?: {
  id?: string;
  name?: string;
  stockQty?: number;
  trackQty?: boolean;
  priceCents?: number;
  variants?: Array<{ id: string; name: string; price_cents: number }>;
}) {
  const id = opts?.id ?? randomUUID();
  return products.upsert({
    id,
    name: opts?.name ?? 'Tracked Item',
    sku: null,
    price_cents: opts?.priceCents ?? 500,
    stock_qty: opts?.stockQty ?? 10,
    category: 'Mains',
    description: null,
    image_url: null,
    available: 1,
    track_qty: opts?.trackQty === false ? 0 : 1,
    variants: opts?.variants ? JSON.stringify(opts.variants) : null,
    updated_at: new Date().toISOString(),
  });
}

export function seedHallAndTable(opts?: { hallName?: string; tableName?: string }) {
  const hall = halls.insert(opts?.hallName ?? `Hall-${randomUUID().slice(0, 6)}`);
  const table = diningTables.insert(hall.id, opts?.tableName ?? 'T1');
  return { hall, table };
}

export function seedIngredient(opts?: {
  id?: string;
  name?: string;
  unit?: 'g' | 'ml' | 'pcs';
  stockQty?: number;
}) {
  return ingredients.upsert({
    id: opts?.id ?? randomUUID(),
    name: opts?.name ?? `Ing-${randomUUID().slice(0, 6)}`,
    unit: opts?.unit ?? 'g',
    stock_qty: opts?.stockQty ?? 1000,
    low_stock_qty: 0,
    active: 1,
  });
}

export function seedRecipe(opts: {
  productId: string;
  variantId?: string | null;
  lines: Array<{ ingredient_id: string; qty: number }>;
}) {
  return recipes.replaceForProduct(opts.productId, [
    {
      variant_id: opts.variantId ?? null,
      lines: opts.lines,
    },
  ]);
}

export function line(opts: {
  productId: string;
  qty?: number;
  unitPriceCents?: number;
  variantName?: string | null;
  id?: string;
}) {
  return {
    id: opts.id ?? randomUUID(),
    product_id: opts.productId,
    qty: opts.qty ?? 1,
    unit_price_cents: opts.unitPriceCents ?? 500,
    variant_name: opts.variantName ?? null,
  };
}
