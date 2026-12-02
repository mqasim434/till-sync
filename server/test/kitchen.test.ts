import { beforeEach, describe, expect, it } from 'vitest';
import { orderItems, orders } from '../src/core/db';
import { nextKitchenStatus } from '../src/modules/kitchen/db';
import { listKitchenTickets, setKitchenStatus } from '../src/modules/kitchen/service';
import { resetTransactionalData, seedTrackedProduct, seedUser } from './helpers/fixtures';
import { randomUUID } from 'node:crypto';

describe('kitchen status transitions', () => {
  it('allows one step forward and back only', () => {
    expect(nextKitchenStatus('queued', 'preparing')).toBe('preparing');
    expect(nextKitchenStatus('preparing', 'ready')).toBe('ready');
    expect(nextKitchenStatus('ready', 'served')).toBe('served');
    expect(nextKitchenStatus('ready', 'preparing')).toBe('preparing');
    expect(nextKitchenStatus('queued', 'ready')).toBeNull();
    expect(nextKitchenStatus('queued', 'served')).toBeNull();
  });
});

describe('kitchen tickets', () => {
  beforeEach(() => {
    resetTransactionalData();
  });

  it('lists open tickets and advances status', () => {
    const user = seedUser({ name: 'Cook', role: 'waiter' });
    const product = seedTrackedProduct({ name: 'Tikka' });
    const orderId = randomUUID();
    const now = new Date().toISOString();
    orders.insertIdempotent({
      id: orderId,
      placed_by_user_id: user.id,
      table_number: '9',
      table_id: null,
      status: 'placed',
      total_cents: 500,
      service_charge_cents: 0,
      note: null,
      created_at: now,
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
      unit_price_cents: 500,
      variant_name: null,
    });

    const tickets = listKitchenTickets();
    expect(tickets.some((t) => t.id === orderId)).toBe(true);
    expect(tickets.find((t) => t.id === orderId)?.kitchen_status).toBe('queued');

    const started = setKitchenStatus(orderId, 'preparing', user.id);
    expect(started?.kitchen_status).toBe('preparing');
    expect(started?.kitchen_started_at).toBeTruthy();

    expect(setKitchenStatus(orderId, 'served', user.id)).toBeNull();

    const ready = setKitchenStatus(orderId, 'ready', user.id);
    expect(ready?.kitchen_status).toBe('ready');

    const served = setKitchenStatus(orderId, 'served', user.id);
    expect(served?.kitchen_status).toBe('served');
    expect(listKitchenTickets().some((t) => t.id === orderId)).toBe(false);
  });
});
