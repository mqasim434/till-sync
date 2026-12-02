import { db } from '../../core/db/connection';
import { hydrateOrder, orders } from '../../core/db/index';
import type { KitchenStatus, Order, OrderWithItems } from '../../types';
import { nextKitchenStatus } from './db';

export type KitchenTicket = OrderWithItems & {
  kitchen_status: KitchenStatus;
  kitchen_started_at: string | null;
  kitchen_ready_at: string | null;
  kitchen_served_at: string | null;
};

function asTicket(order: Order): KitchenTicket {
  const hydrated = hydrateOrder(order);
  return {
    ...hydrated,
    kitchen_status: (order.kitchen_status ?? 'queued') as KitchenStatus,
    kitchen_started_at: order.kitchen_started_at ?? null,
    kitchen_ready_at: order.kitchen_ready_at ?? null,
    kitchen_served_at: order.kitchen_served_at ?? null,
  };
}

export function hasRecentKitchenDevice(withinMs = 5 * 60 * 1000): boolean {
  const since = new Date(Date.now() - withinMs).toISOString();
  const row = db
    .prepare(
      `SELECT COUNT(*) AS c FROM devices
       WHERE app = 'kitchen' AND revoked = 0 AND last_seen >= ?`,
    )
    .get(since) as { c: number };
  return row.c > 0;
}

/** Open kitchen tickets: not cancelled, not served. */
export function listKitchenTickets(station?: string | null): KitchenTicket[] {
  const rows = db
    .prepare(
      `SELECT * FROM orders
       WHERE status != 'cancelled'
         AND COALESCE(kitchen_status, 'queued') != 'served'
       ORDER BY created_at ASC`,
    )
    .all() as Order[];

  let tickets = rows.map(asTicket);

  if (station && station.trim()) {
    const wanted = station.trim();
    const stationCats = db
      .prepare(
        `SELECT name FROM categories WHERE station IS NOT NULL AND lower(station) = lower(?)`,
      )
      .all(wanted) as Array<{ name: string }>;
    const names = new Set(stationCats.map((c) => c.name.toLowerCase()));
    if (names.size === 0) return [];

    tickets = tickets
      .map((t) => {
        const items = t.items.filter((item) => {
          const product = db
            .prepare(`SELECT category FROM products WHERE id = ?`)
            .get(item.product_id) as { category: string | null } | undefined;
          const cat = (product?.category ?? '').toLowerCase();
          return names.has(cat);
        });
        if (items.length === 0) return null;
        return { ...t, items };
      })
      .filter((t): t is KitchenTicket => t != null);
  }

  return tickets;
}

export function setKitchenStatus(
  orderId: string,
  status: KitchenStatus,
  _userId: string,
): KitchenTicket | null {
  const existing = orders.getById(orderId);
  if (!existing || existing.status === 'cancelled') return null;

  const current = (existing.kitchen_status ?? 'queued') as KitchenStatus;
  const allowed = nextKitchenStatus(current, status);
  if (!allowed) return null;

  const now = new Date().toISOString();
  const started =
    status === 'preparing'
      ? now
      : status === 'queued'
        ? null
        : (existing.kitchen_started_at ?? null);
  const ready =
    status === 'ready'
      ? now
      : status === 'preparing' || status === 'queued'
        ? null
        : (existing.kitchen_ready_at ?? null);
  const served =
    status === 'served'
      ? now
      : status === 'ready' || status === 'preparing' || status === 'queued'
        ? null
        : (existing.kitchen_served_at ?? null);

  db.prepare(
    `UPDATE orders SET
       kitchen_status = ?,
       kitchen_started_at = ?,
       kitchen_ready_at = ?,
       kitchen_served_at = ?
     WHERE id = ?`,
  ).run(status, started, ready, served, orderId);

  const updated = orders.getById(orderId);
  return updated ? asTicket(updated) : null;
}
