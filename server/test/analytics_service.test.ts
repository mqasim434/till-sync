import { beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../src/core/services/printService', () => ({
  printOrderReceipts: vi.fn(async () => true),
  printCustomerBill: vi.fn(async () => true),
}));

import { randomUUID } from 'node:crypto';
import { getAnalyticsSummary, getDailyReport } from '../src/core/services/analyticsService';
import {
  applyOrderServiceCharge,
  cancelOrder,
  markOrderPaid,
  submitOrder,
} from '../src/core/services/orderService';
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

async function placeAndPay(opts: {
  userId: string;
  productId: string;
  qty?: number;
  unitPriceCents?: number;
  orderType?: 'dine_in' | 'takeaway' | 'delivery';
  serviceChargeCents?: number;
}) {
  const orderId = randomUUID();
  const qty = opts.qty ?? 1;
  const unit = opts.unitPriceCents ?? 500;
  submitOrder({
    id: orderId,
    placed_by_user_id: opts.userId,
    order_type: opts.orderType ?? 'takeaway',
    total_cents: qty * unit,
    items: [line({ productId: opts.productId, qty, unitPriceCents: unit })],
  });
  await applyOrderServiceCharge(orderId, opts.serviceChargeCents ?? 0);
  return markOrderPaid(orderId);
}

describe('getDailyReport / getAnalyticsSummary', () => {
  beforeEach(() => {
    resetTransactionalData();
  });

  it('counts only paid non-cancelled orders for today', async () => {
    const user = seedUser();
    const burger = seedTrackedProduct({ name: 'Burger', priceCents: 500 });
    const salad = seedTrackedProduct({ name: 'Salad', priceCents: 300 });

    await placeAndPay({
      userId: user.id,
      productId: burger.id,
      qty: 2,
      unitPriceCents: 500,
      serviceChargeCents: 50,
    });
    await placeAndPay({
      userId: user.id,
      productId: salad.id,
      qty: 1,
      unitPriceCents: 300,
      orderType: 'delivery',
      serviceChargeCents: 100,
    });

    // Unpaid order must not appear.
    submitOrder({
      id: randomUUID(),
      placed_by_user_id: user.id,
      order_type: 'takeaway',
      total_cents: 9999,
      items: [line({ productId: burger.id, qty: 9, unitPriceCents: 1111 })],
    });

    const day = today();
    const report = getDailyReport(day);
    expect(report.date).toBe(day);
    expect(report.order_count).toBe(2);
    // 1000+50 + 300+100
    expect(report.total_sale_cents).toBe(1450);
    expect(report.items_subtotal_cents).toBe(1300);
    expect(report.service_charge_cents).toBe(50);
    expect(report.delivery_charge_cents).toBe(100);
    expect(report.products.map((p) => p.name).sort()).toEqual(['Burger', 'Salad'].sort());

    const summary = getAnalyticsSummary(day, day);
    expect(summary.order_count).toBe(2);
    expect(summary.total_revenue_cents).toBe(1450);
    expect(summary.top_products.length).toBeGreaterThanOrEqual(1);
    expect(summary.revenue_by_day).toHaveLength(1);
    expect(summary.revenue_by_day[0].day).toBe(day);
  });

  it('excludes cancelled orders even if previously paid path was incomplete', async () => {
    const user = seedUser();
    const product = seedTrackedProduct();
    // Only unpaid then cancelled — never in paid report.
    const id = randomUUID();
    submitOrder({
      id,
      placed_by_user_id: user.id,
      order_type: 'takeaway',
      total_cents: 500,
      items: [line({ productId: product.id })],
    });
    cancelOrder(id, user.id);

    const report = getDailyReport(today());
    expect(report.order_count).toBe(0);
    expect(report.total_sale_cents).toBe(0);
  });
});
