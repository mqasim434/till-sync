import { beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../src/core/services/printService', () => ({
  printOrderReceipts: vi.fn(async () => true),
  printCustomerBill: vi.fn(async () => true),
}));

import { randomUUID } from 'node:crypto';
import { diningTables, getFloorPlan, halls, orders } from '../src/core/db';
import {
  applyOrderServiceCharge,
  cancelOrder,
  submitOrder,
} from '../src/core/services/orderService';
import {
  line,
  resetTransactionalData,
  seedHallAndTable,
  seedTrackedProduct,
  seedUser,
} from './helpers/fixtures';
import { hallBody, tableBody } from '../src/modules/tables/routes';
import { Limits } from '../src/validation/limits';

describe('floor occupancy', () => {
  beforeEach(() => {
    resetTransactionalData();
  });

  it('marks a dine-in table occupied after place, free after cancel', () => {
    const user = seedUser();
    const product = seedTrackedProduct();
    const { table } = seedHallAndTable({ tableName: '5' });
    const orderId = randomUUID();

    submitOrder({
      id: orderId,
      placed_by_user_id: user.id,
      order_type: 'dine_in',
      table_id: table.id,
      total_cents: 500,
      items: [line({ productId: product.id })],
    });

    const occupied = diningTables.listWithStatus().find((t) => t.id === table.id)!;
    expect(occupied.occupied).toBe(true);
    expect(occupied.occupied_by_order_id).toBe(orderId);
    expect(diningTables.occupiedMap().get(table.id)).toBe(orderId);

    cancelOrder(orderId, user.id);
    expect(diningTables.occupiedMap().has(table.id)).toBe(false);
    expect(diningTables.listWithStatus().find((t) => t.id === table.id)!.occupied).toBe(false);
  });

  it('does not occupy tables for takeaway orders', () => {
    const user = seedUser();
    const product = seedTrackedProduct();
    const { table } = seedHallAndTable();

    submitOrder({
      id: randomUUID(),
      placed_by_user_id: user.id,
      order_type: 'takeaway',
      table_id: table.id,
      table_number: table.name,
      total_cents: 500,
      items: [line({ productId: product.id })],
    });

    expect(diningTables.occupiedMap().has(table.id)).toBe(false);
  });

  it('frees the table once the customer bill is printed', async () => {
    const user = seedUser();
    const product = seedTrackedProduct();
    const { table } = seedHallAndTable();
    const orderId = randomUUID();

    submitOrder({
      id: orderId,
      placed_by_user_id: user.id,
      order_type: 'dine_in',
      table_id: table.id,
      total_cents: 500,
      items: [line({ productId: product.id })],
    });
    expect(diningTables.occupiedMap().has(table.id)).toBe(true);

    await applyOrderServiceCharge(orderId, 0);
    expect(orders.getById(orderId)?.printed_at).toBeTruthy();
    expect(diningTables.occupiedMap().has(table.id)).toBe(false);
  });

  it('release() clears table assignment on the open order', () => {
    const user = seedUser();
    const product = seedTrackedProduct();
    const { table } = seedHallAndTable();
    const orderId = randomUUID();

    submitOrder({
      id: orderId,
      placed_by_user_id: user.id,
      order_type: 'dine_in',
      table_id: table.id,
      total_cents: 500,
      items: [line({ productId: product.id })],
    });

    const result = diningTables.release(table.id);
    expect(result.released).toBe(true);
    expect(result.order_id).toBe(orderId);
    expect(diningTables.occupiedMap().has(table.id)).toBe(false);

    const order = orders.getById(orderId)!;
    expect(order.status).toBe('placed');
    expect(order.table_id).toBeNull();
    expect(order.table_number).toBeNull();

    expect(diningTables.release(table.id).released).toBe(false);
  });

  it('matches legacy orders by table_number label when table_id is missing', () => {
    const user = seedUser();
    const product = seedTrackedProduct();
    const { table } = seedHallAndTable({ tableName: '7' });

    // Simulate older client that only sent table_number (possibly with T prefix).
    submitOrder({
      id: randomUUID(),
      placed_by_user_id: user.id,
      order_type: 'dine_in',
      table_number: 'T7',
      total_cents: 500,
      items: [line({ productId: product.id })],
    });

    expect(diningTables.occupiedMap().get(table.id)).toBeTruthy();
    expect(getFloorPlan().tables.find((t) => t.id === table.id)?.occupied).toBe(true);
  });

  it('rejects a second open dine-in order on the same table', () => {
    const user = seedUser();
    const product = seedTrackedProduct();
    const { table } = seedHallAndTable();

    submitOrder({
      id: randomUUID(),
      placed_by_user_id: user.id,
      order_type: 'dine_in',
      table_id: table.id,
      total_cents: 500,
      items: [line({ productId: product.id })],
    });

    expect(() =>
      submitOrder({
        id: randomUUID(),
        placed_by_user_id: user.id,
        order_type: 'dine_in',
        table_id: table.id,
        total_cents: 500,
        items: [line({ productId: product.id })],
      }),
    ).toThrow(/already occupied/i);
  });
});

describe('hall / table uniqueness schemas', () => {
  it('enforces name length caps', () => {
    expect(hallBody.safeParse({ name: 'x'.repeat(Limits.hallName) }).success).toBe(true);
    expect(hallBody.safeParse({ name: 'x'.repeat(Limits.hallName + 1) }).success).toBe(false);
    expect(
      tableBody.safeParse({
        hall_id: 'h1',
        name: 'x'.repeat(Limits.diningTableName),
      }).success,
    ).toBe(true);
    expect(
      tableBody.safeParse({
        hall_id: 'h1',
        name: 'x'.repeat(Limits.diningTableName + 1),
      }).success,
    ).toBe(false);
  });

  it('prevents duplicate hall and table names in DB helpers', () => {
    resetTransactionalData();
    const hall = halls.insert('Main');
    expect(halls.getByName('main')?.id).toBe(hall.id);
    diningTables.insert(hall.id, '1');
    expect(diningTables.getByHallAndName(hall.id, '1')).toBeTruthy();
  });
});
