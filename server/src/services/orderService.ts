import { randomUUID } from 'node:crypto';
import {
  hydrateOrder,
  orderItems,
  orders,
  products,
  stockMovements,
  withTransaction,
} from '../db/db';
import type { OrderWithItems, SubmitOrderPayload, SyncStatus } from '../types';
import { broadcast } from '../ws/broadcast';
import { printOrderReceipts } from './printService';

export interface SubmitResult {
  status: SyncStatus;
  order: OrderWithItems;
}

export function submitOrder(payload: SubmitOrderPayload): SubmitResult {
  if (!payload.id || !payload.placed_by_user_id || !Array.isArray(payload.items) || payload.items.length === 0) {
    throw new Error('Invalid order payload');
  }

  try {
    return submitOrderInner(payload);
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    throw new Error(message.includes('FOREIGN KEY') ? 'Could not save order (missing product or staff). Sign out, sign in, and try again.' : message);
  }
}

function submitOrderInner(payload: SubmitOrderPayload): SubmitResult {
  if (!payload.id || !payload.placed_by_user_id || !Array.isArray(payload.items) || payload.items.length === 0) {
    throw new Error('Invalid order payload');
  }

  const { inserted, order } = withTransaction(() => {
    const createdAt = payload.created_at ?? new Date().toISOString();
    const { row, inserted } = orders.insertIdempotent({
      id: payload.id,
      placed_by_user_id: payload.placed_by_user_id,
      table_number: payload.table_number ?? null,
      status: 'placed',
      total_cents: payload.total_cents,
      service_charge_cents: Math.max(0, Math.round(payload.service_charge_cents ?? 0)),
      note: payload.note ?? null,
      created_at: createdAt,
      cancelled_at: null,
      cancelled_by_user_id: null,
      printed_at: null,
      synced_at: new Date().toISOString(),
      source: payload.source === 'online' ? 'online' : 'tablet',
    });

    if (!inserted) {
      return { inserted: false, order: hydrateOrder(row) };
    }

    for (const item of payload.items) {
      orderItems.insertIdempotent({
        id: item.id,
        order_id: payload.id,
        product_id: item.product_id,
        qty: item.qty,
        unit_price_cents: item.unit_price_cents,
        variant_name: item.variant_name ?? null,
      });

      const catalog = products.getById(item.product_id);
      if (catalog && catalog.track_qty === 0) {
        continue;
      }

      const { inserted: movementInserted } = stockMovements.insertIdempotent({
        id: randomUUID(),
        product_id: item.product_id,
        delta: -Math.abs(item.qty),
        reason: 'sale',
        order_id: payload.id,
        created_at: createdAt,
      });

      if (movementInserted) {
        const updated = products.applyStockDelta(item.product_id, -Math.abs(item.qty));
        if (updated) {
          broadcast({ type: 'stock.updated', product_id: updated.id, new_qty: updated.stock_qty });
          broadcast({ type: 'catalog.updated', product: updated });
        }
      }
    }

    return { inserted: true, order: hydrateOrder(orders.getById(payload.id)!) };
  });

  if (inserted) {
    void printOrderReceipts(order).then((printed) => {
      if (printed) orders.markPrinted(order.id);
    });
    broadcast({ type: 'order.created', order });
  }

  return { status: inserted ? 'synced' : 'already_synced', order };
}

export function cancelOrder(orderId: string, cancelledByUserId: string): OrderWithItems {
  return withTransaction(() => {
    const existing = orders.getById(orderId);
    if (!existing) {
      throw new Error('Order not found');
    }
    if (existing.status === 'cancelled') {
      return hydrateOrder(existing);
    }

    const cancelled = orders.cancel(orderId, cancelledByUserId);
    if (!cancelled) {
      throw new Error('Order not found');
    }

    const items = orderItems.listByOrder(orderId);
    const now = new Date().toISOString();
    for (const item of items) {
      const catalog = products.getById(item.product_id);
      if (catalog && catalog.track_qty === 0) continue;
      const { inserted } = stockMovements.insertIdempotent({
        id: randomUUID(),
        product_id: item.product_id,
        delta: Math.abs(item.qty),
        reason: 'cancel',
        order_id: orderId,
        created_at: now,
      });
      if (inserted) {
        const updated = products.applyStockDelta(item.product_id, Math.abs(item.qty));
        if (updated) {
          broadcast({ type: 'stock.updated', product_id: updated.id, new_qty: updated.stock_qty });
          broadcast({ type: 'catalog.updated', product: updated });
        }
      }
    }

    const hydrated = hydrateOrder(cancelled);
    broadcast({ type: 'order.cancelled', order_id: orderId, order: hydrated });
    return hydrated;
  });
}
