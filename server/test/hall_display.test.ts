import { randomUUID } from 'node:crypto';
import { beforeEach, describe, expect, it } from 'vitest';
import { orderItems, orders, settings } from '../src/core/db';
import { db } from '../src/core/db/connection';
import { devices } from '../src/core/db/devices';
import {
  createDisplayPairingCode,
  getDisplayQueue,
  pairDisplay,
  requireDisplayToken,
} from '../src/modules/hall_display/service';
import { setKitchenStatus } from '../src/modules/kitchen/service';
import { resetTransactionalData, seedTrackedProduct, seedUser } from './helpers/fixtures';

describe('hall display pairing and queue', () => {
  beforeEach(() => {
    resetTransactionalData();
    settings.set({
      hall_display_show_minutes: 10,
      hall_display_message: 'Collect at the counter',
    });
  });

  it('pairs with a one-time code and issues a display token', () => {
    const created = createDisplayPairingCode();
    expect(created.code).toMatch(/^\d{6}$/);
    expect(created.qr_payload).toContain(created.code);

    const deviceId = randomUUID();
    const paired = pairDisplay({ code: created.code, deviceId, name: 'TV-1' });
    expect(paired.ok).toBe(true);
    if (!paired.ok) return;

    const auth = requireDisplayToken(paired.token);
    expect(auth.ok).toBe(true);

    const reuse = pairDisplay({ code: created.code, deviceId: randomUUID() });
    expect(reuse.ok).toBe(false);

    const device = devices.getById(deviceId);
    expect(device?.app).toBe('display');
  });

  it('queue includes customer/table but omits prices and product lines', () => {
    const user = seedUser({ name: 'Secret Staff Name', role: 'waiter' });
    const product = seedTrackedProduct({ name: 'Hidden Burger', priceCents: 99900 });
    const orderId = randomUUID();
    const now = new Date().toISOString();
    const inserted = orders.insertIdempotent({
      id: orderId,
      placed_by_user_id: user.id,
      table_number: 'T-12',
      table_id: null,
      status: 'placed',
      total_cents: 99900,
      service_charge_cents: 0,
      note: 'Ayesha Khan',
      created_at: now,
      cancelled_at: null,
      cancelled_by_user_id: null,
      printed_at: null,
      synced_at: null,
      source: 'tablet',
      order_type: 'takeaway',
      payment_status: 'unpaid',
      paid_at: null,
    });
    orderItems.insertIdempotent({
      id: randomUUID(),
      order_id: orderId,
      product_id: product.id,
      qty: 1,
      unit_price_cents: 99900,
      variant_name: null,
    });

    const displayNo = inserted.row.display_no!;
    setKitchenStatus(orderId, 'preparing', user.id);

    const queue = getDisplayQueue();
    expect(queue.message).toBe('Collect at the counter');
    expect(queue.preparing).toEqual([
      {
        display_no: displayNo,
        order_type: 'takeaway',
        customer_name: 'Ayesha Khan',
        table_number: 'T-12',
      },
    ]);
    expect(queue.ready).toEqual([]);

    const json = JSON.stringify(queue);
    expect(json).not.toMatch(/99900|Secret Staff|Hidden Burger|phone/i);

    setKitchenStatus(orderId, 'ready', user.id);
    const readyQueue = getDisplayQueue();
    expect(readyQueue.preparing).toEqual([]);
    expect(readyQueue.ready[0]?.display_no).toBe(displayNo);
    expect(readyQueue.ready[0]?.order_type).toBe('takeaway');
    expect(readyQueue.ready[0]?.customer_name).toBe('Ayesha Khan');
    expect(readyQueue.ready[0]?.table_number).toBe('T-12');
    expect(readyQueue.ready[0]?.ready_at).toBeTruthy();
  });

  it('hides ready orders older than show_minutes', () => {
    const user = seedUser({ role: 'kitchen' });
    const product = seedTrackedProduct();
    const orderId = randomUUID();
    const now = new Date();
    orders.insertIdempotent({
      id: orderId,
      placed_by_user_id: user.id,
      table_number: null,
      table_id: null,
      status: 'placed',
      total_cents: 100,
      service_charge_cents: 0,
      note: null,
      created_at: now.toISOString(),
      cancelled_at: null,
      cancelled_by_user_id: null,
      printed_at: null,
      synced_at: null,
      source: 'tablet',
      order_type: 'dine_in',
      payment_status: 'unpaid',
      paid_at: null,
    });
    orderItems.insertIdempotent({
      id: randomUUID(),
      order_id: orderId,
      product_id: product.id,
      qty: 1,
      unit_price_cents: 100,
      variant_name: null,
    });

    const oldReady = new Date(now.getTime() - 20 * 60_000).toISOString();
    db.prepare(
      `UPDATE orders SET kitchen_status = 'ready', kitchen_ready_at = ? WHERE id = ?`,
    ).run(oldReady, orderId);

    settings.set({ hall_display_show_minutes: 10 });
    expect(getDisplayQueue().ready).toEqual([]);
  });
});
