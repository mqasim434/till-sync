import {
  diningTables,
  hydrateOrder,
  getFloorPlan,
  orderItems,
  orders,
  withTransaction,
} from '../db';
import { requireModule } from '../modules';
import type { OrderWithItems, SubmitOrderPayload, SyncStatus } from '../../types';
import { applyOrderLineStock } from '../../modules/inventory/service';
import { broadcast } from '../ws/broadcast';
import { printCustomerBill, printOrderReceipts } from './printService';

function emitFloor(): void {
  if (!requireModule('tables')) return;
  broadcast({ type: 'floor.updated', floor: getFloorPlan() });
}

function maybeApplyOrderLineStock(
  ...args: Parameters<typeof applyOrderLineStock>
): void {
  if (!requireModule('inventory')) return;
  applyOrderLineStock(...args);
}

function resolveTable(payload: SubmitOrderPayload): { tableId: string | null; tableNumber: string | null } {
  const orderType =
    payload.order_type === 'takeaway' || payload.order_type === 'delivery' ? payload.order_type : 'dine_in';
  if (orderType !== 'dine_in') {
    return { tableId: null, tableNumber: payload.table_number?.trim() || null };
  }

  const tableId = payload.table_id?.trim() || null;
  if (tableId && requireModule('tables')) {
    const table = diningTables.getById(tableId);
    if (!table || table.active !== 1) throw new Error('Selected table is not available');
    const occupied = diningTables.occupiedMap();
    if (occupied.has(tableId) && occupied.get(tableId) !== payload.id) {
      throw new Error(`Table ${table.name} is already occupied`);
    }
    return { tableId: table.id, tableNumber: table.name };
  }

  // Tables module off (or free-text): keep label only, no table_id occupancy checks.
  const label = payload.table_number?.trim() || null;
  return { tableId: null, tableNumber: label };
}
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
    const source = payload.source === 'online' ? 'online' : 'tablet';
    const { tableId, tableNumber } = resolveTable(payload);
    const { row, inserted } = orders.insertIdempotent({
      id: payload.id,
      placed_by_user_id: payload.placed_by_user_id,
      table_number: tableNumber,
      table_id: tableId,
      status: 'placed',
      total_cents: payload.total_cents,
      // Charges are always applied later at the order booth.
      service_charge_cents: 0,
      note: payload.note ?? null,
      created_at: createdAt,
      cancelled_at: null,
      cancelled_by_user_id: null,
      printed_at: null,
      synced_at: new Date().toISOString(),
      source,
      order_type:
        payload.order_type === 'takeaway' || payload.order_type === 'delivery' ? payload.order_type : 'dine_in',
      payment_status: 'unpaid',
      paid_at: null,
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
    }

    maybeApplyOrderLineStock({
      items: payload.items,
      orderId: payload.id,
      sign: -1,
      reason: 'sale',
      createdAt,
    });

    return { inserted: true, order: hydrateOrder(orders.getById(payload.id)!) };
  });

  if (inserted) {
    // Always kitchen ticket on place; customer bill prints later at the booth.
    void printOrderReceipts(order, { customer: false, kitchen: true }).catch((err) => {
      const message = err instanceof Error ? err.message : String(err);
      console.warn('[print] kitchen ticket failed (order still saved):', message);
    });
    broadcast({ type: 'order.created', order });
    emitFloor();
  }

  return { status: inserted ? 'synced' : 'already_synced', order };
}

export type UpdateOrderPayload = {
  table_number?: string | null;
  table_id?: string | null;
  note?: string | null;
  total_cents: number;
  order_type?: 'dine_in' | 'takeaway' | 'delivery';
  items: SubmitOrderPayload['items'];
};

/** Edit a pending (unprinted) order, then re-print the kitchen ticket. */
export function updateOrder(orderId: string, payload: UpdateOrderPayload): OrderWithItems {
  if (!Array.isArray(payload.items) || payload.items.length === 0) {
    throw new Error('Order must have at least one item');
  }

  const updated = withTransaction(() => {
    const existing = orders.getById(orderId);
    if (!existing) throw new Error('Order not found');
    if (existing.status === 'cancelled') throw new Error('Order is cancelled');
    if (existing.printed_at) throw new Error('Bill already printed — cannot edit');

    const oldItems = orderItems.listByOrder(orderId);
    const now = new Date().toISOString();

    maybeApplyOrderLineStock({
      items: oldItems,
      orderId,
      sign: 1,
      reason: 'edit_restock',
      createdAt: now,
    });

    orderItems.deleteByOrder(orderId);

    const { tableId, tableNumber } = resolveTable({
      id: orderId,
      placed_by_user_id: existing.placed_by_user_id,
      table_id: payload.table_id,
      table_number: payload.table_number,
      order_type: payload.order_type ?? existing.order_type,
      total_cents: payload.total_cents,
      items: payload.items,
    });

    const row = orders.updatePending(orderId, {
      table_number: tableNumber,
      table_id: tableId,
      note: payload.note ?? null,
      total_cents: payload.total_cents,
      order_type:
        payload.order_type === 'takeaway' || payload.order_type === 'delivery'
          ? payload.order_type
          : 'dine_in',
    });
    if (!row) throw new Error('Could not update order');

    for (const item of payload.items) {
      orderItems.insert({
        id: item.id,
        order_id: orderId,
        product_id: item.product_id,
        qty: item.qty,
        unit_price_cents: item.unit_price_cents,
        variant_name: item.variant_name ?? null,
      });
    }

    maybeApplyOrderLineStock({
      items: payload.items,
      orderId,
      sign: -1,
      reason: 'edit_sale',
      createdAt: now,
    });

    return hydrateOrder(orders.getById(orderId)!);
  });

  void printOrderReceipts(updated, { customer: false, kitchen: true }).catch((err) => {
    const message = err instanceof Error ? err.message : String(err);
    console.warn('[print] kitchen ticket failed after edit (order still saved):', message);
  });
  broadcast({ type: 'order.updated', order: updated });
  emitFloor();
  return updated;
}

/** Admin sets service/delivery charge on the booth, then customer bill prints. */
export async function applyOrderServiceCharge(
  orderId: string,
  serviceChargeCents: number,
): Promise<{ order: OrderWithItems; printed: boolean; print_error?: string }> {
  const updated = withTransaction(() => {
    const existing = orders.getById(orderId);
    if (!existing) {
      throw new Error(
        'Order not found on host. Open Order booth again to refresh, or restart the host with the latest server/dist.',
      );
    }
    if (existing.status === 'cancelled') {
      throw new Error('Order is cancelled');
    }
    const row = orders.setServiceCharge(orderId, serviceChargeCents);
    if (!row) throw new Error('Could not update service charge');
    return hydrateOrder(row);
  });

  broadcast({ type: 'order.updated', order: updated });

  // Live/CI harness: skip hardware print but still mark billed.
  if (process.env.TILLSYNC_SKIP_PRINT === '1') {
    orders.markPrinted(updated.id);
    const finalOrder = hydrateOrder(orders.getById(updated.id)!);
    broadcast({ type: 'order.updated', order: finalOrder });
    emitFloor();
    return { order: finalOrder, printed: true };
  }

  // Charge is kept even if the printer fails — client can retry print.
  let printed = false;
  try {
    printed = await printCustomerBill(updated);
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    console.warn('[print] customer bill threw (charge kept):', message);
    return { order: updated, printed: false, print_error: message };
  }
  orders.markPrinted(updated.id);
  const finalOrder = hydrateOrder(orders.getById(updated.id)!);
  broadcast({ type: 'order.updated', order: finalOrder });
  emitFloor();
  return { order: finalOrder, printed };
}

/** Admin marks billed order as paid — leaves All orders and enters Sales. */
export function markOrderPaid(orderId: string): OrderWithItems {
  const updated = withTransaction(() => {
    const existing = orders.getById(orderId);
    if (!existing) throw new Error('Order not found');
    if (existing.status === 'cancelled') throw new Error('Order is cancelled');
    if (!existing.printed_at) throw new Error('Print the customer bill before marking paid');
    const row = orders.markPaid(orderId);
    if (!row) throw new Error('Could not mark order paid');
    return hydrateOrder(row);
  });
  broadcast({ type: 'order.updated', order: updated });
  return updated;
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
    maybeApplyOrderLineStock({
      items,
      orderId,
      sign: 1,
      reason: 'cancel',
      createdAt: new Date().toISOString(),
    });

    const hydrated = hydrateOrder(cancelled);
    broadcast({ type: 'order.cancelled', order_id: orderId, order: hydrated });
    emitFloor();
    return hydrated;
  });
}
