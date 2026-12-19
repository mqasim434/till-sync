import { beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../src/services/printService', () => ({
  printOrderReceipts: vi.fn(async () => true),
  printCustomerBill: vi.fn(async () => true),
}));

import { randomUUID } from 'node:crypto';
import { businessDays, db, orders } from '../src/db/db';
import { submitOrder } from '../src/services/orderService';
import { line, resetTransactionalData, seedTrackedProduct, seedUser } from './helpers/fixtures';

function place(userId: string, productId: string, createdAt?: string) {
  return submitOrder({
    id: randomUUID(),
    placed_by_user_id: userId,
    order_type: 'takeaway',
    total_cents: 500,
    created_at: createdAt,
    items: [line({ productId, qty: 1, unitPriceCents: 500 })],
  });
}

describe('business day', () => {
  beforeEach(() => {
    resetTransactionalData();
  });

  it('keeps numbering after midnight until day end', () => {
    const user = seedUser();
    const product = seedTrackedProduct({ stockQty: 20 });
    const open = businessDays.current();

    const first = place(user.id, product.id, open.started_at);
    const afterMidnight = new Date(Date.parse(open.started_at) + 26 * 60 * 60 * 1000).toISOString();
    db.prepare(`UPDATE business_days SET started_at = ? WHERE id = ?`).run(
      new Date(Date.parse(open.started_at) - 2 * 60 * 60 * 1000).toISOString(),
      open.id,
    );

    const second = place(user.id, product.id, afterMidnight);

    expect(first.order.display_no).toBe(1);
    expect(second.order.display_no).toBe(2);
    expect(second.order.day_key).toBe(open.day_key);
    expect(orders.listCurrentBusinessDay().map((o) => o.id)).toEqual(
      expect.arrayContaining([first.order.id, second.order.id]),
    );
  });

  it('starts the next order from 1 after day end', () => {
    const user = seedUser();
    const product = seedTrackedProduct({ stockQty: 20 });

    const before = place(user.id, product.id);
    expect(before.order.display_no).toBe(1);

    const ended = businessDays.endCurrent();
    expect(ended.previous?.id).toBeTruthy();
    expect(ended.current.id).not.toBe(ended.previous?.id);

    const after = place(user.id, product.id);
    expect(after.order.display_no).toBe(1);
    expect(after.order.business_day_id).toBe(ended.current.id);
    expect(orders.listCurrentBusinessDay().map((o) => o.id)).toEqual([after.order.id]);
  });
});
