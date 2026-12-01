import { beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../src/core/services/printService', () => ({
  printOrderReceipts: vi.fn(async () => true),
  printCustomerBill: vi.fn(async () => true),
}));

import { randomUUID } from 'node:crypto';
import { expenseCategories, expenses } from '../src/core/db';
import { getPnlSummary } from '../src/core/services/analyticsService';
import {
  applyOrderServiceCharge,
  markOrderPaid,
  submitOrder,
} from '../src/core/services/orderService';
import { expenseCategoryNameBody, expenseUpsertBody } from '../src/modules/expenses/routes';
import { Limits } from '../src/validation/limits';
import {
  line,
  resetTransactionalData,
  seedTrackedProduct,
  seedUser,
} from './helpers/fixtures';

function today(): string {
  const d = new Date();
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

describe('expense categories + expenses', () => {
  beforeEach(() => {
    resetTransactionalData();
  });

  it('seeds default categories and enforces unique names', () => {
    const list = expenseCategories.list();
    expect(list.map((c) => c.name)).toEqual(
      expect.arrayContaining(['Rent', 'Utilities', 'Supplies', 'Wages', 'Other']),
    );
    expect(() => expenseCategories.insert('Rent')).toThrow();
    const parsed = expenseCategoryNameBody.safeParse({ name: 'x'.repeat(Limits.categoryName + 1) });
    expect(parsed.success).toBe(false);
  });

  it('creates, lists, and soft-deletes expenses', () => {
    const user = seedUser({ role: 'admin' });
    const cat = expenseCategories.list().find((c) => c.name === 'Supplies')!;
    const spentAt = `${today()}T10:30:00.000Z`;

    const created = expenses.upsert({
      title: 'Napkins',
      description: 'Weekly restock',
      category_id: cat.id,
      amount_cents: 2500,
      spent_at: spentAt,
      created_by_user_id: user.id,
    });
    expect(created.category_name).toBe('Supplies');
    expect(created.amount_cents).toBe(2500);

    const listed = expenses.list({ from: today(), to: today() });
    expect(listed).toHaveLength(1);
    expect(listed[0].id).toBe(created.id);

    expect(expenses.softDelete(created.id)).toBe(true);
    expect(expenses.list({ from: today(), to: today() })).toHaveLength(0);
    expect(expenses.getById(created.id)?.deleted).toBe(1);
  });

  it('rejects over-max title/description via Zod', () => {
    const catId = expenseCategories.list()[0].id;
    expect(
      expenseUpsertBody.safeParse({
        title: 'x'.repeat(Limits.expenseTitle + 1),
        category_id: catId,
        amount_cents: 100,
        spent_at: `${today()}T12:00:00.000Z`,
      }).success,
    ).toBe(false);
    expect(
      expenseUpsertBody.safeParse({
        title: 'Ok',
        description: 'x'.repeat(Limits.expenseDescription + 1),
        category_id: catId,
        amount_cents: 100,
        spent_at: `${today()}T12:00:00.000Z`,
      }).success,
    ).toBe(false);
  });
});

describe('getPnlSummary', () => {
  beforeEach(() => {
    resetTransactionalData();
  });

  it('returns sales minus expenses for a fixture day', async () => {
    const user = seedUser({ role: 'admin' });
    const product = seedTrackedProduct({ name: 'Burger', priceCents: 1000 });
    const orderId = randomUUID();
    submitOrder({
      id: orderId,
      placed_by_user_id: user.id,
      order_type: 'takeaway',
      total_cents: 1000,
      items: [line({ productId: product.id, qty: 1, unitPriceCents: 1000 })],
    });
    await applyOrderServiceCharge(orderId, 0);
    await markOrderPaid(orderId);

    const cat = expenseCategories.list().find((c) => c.name === 'Rent')!;
    expenses.upsert({
      title: 'Shop rent',
      category_id: cat.id,
      amount_cents: 300,
      spent_at: `${today()}T09:00:00.000Z`,
      created_by_user_id: user.id,
    });
    expenses.upsert({
      title: 'Water',
      category_id: expenseCategories.list().find((c) => c.name === 'Utilities')!.id,
      amount_cents: 100,
      spent_at: `${today()}T11:00:00.000Z`,
      created_by_user_id: user.id,
    });

    const pnl = getPnlSummary(today(), today());
    expect(pnl.sales_cents).toBe(1000);
    expect(pnl.expenses_cents).toBe(400);
    expect(pnl.net_cents).toBe(600);
    expect(pnl.by_category).toHaveLength(2);
    expect(pnl.expenses).toHaveLength(2);
  });
});
