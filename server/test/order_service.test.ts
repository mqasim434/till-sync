import { beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../src/services/printService', () => ({
  printOrderReceipts: vi.fn(async () => true),
  printCustomerBill: vi.fn(async () => true),
}));

import { randomUUID } from 'node:crypto';
import { diningTables, ingredients, orders, products } from '../src/db/db';
import {
  applyOrderServiceCharge,
  cancelOrder,
  markOrderPaid,
  submitOrder,
  updateOrder,
} from '../src/services/orderService';
import {
  line,
  resetTransactionalData,
  seedHallAndTable,
  seedIngredient,
  seedRecipe,
  seedTrackedProduct,
  seedUser,
} from './helpers/fixtures';

describe('orderService', () => {
  beforeEach(() => {
    resetTransactionalData();
  });

  describe('submitOrder', () => {
    it('places a takeaway order and deducts tracked product stock', () => {
      const user = seedUser();
      const product = seedTrackedProduct({ stockQty: 10 });

      const result = submitOrder({
        id: randomUUID(),
        placed_by_user_id: user.id,
        order_type: 'takeaway',
        table_number: 'Walk-in',
        total_cents: 1000,
        items: [line({ productId: product.id, qty: 2, unitPriceCents: 500 })],
      });

      expect(result.status).toBe('synced');
      expect(result.order.status).toBe('placed');
      expect(result.order.payment_status).toBe('unpaid');
      expect(result.order.items).toHaveLength(1);
      expect(products.getById(product.id)?.stock_qty).toBe(8);
    });

    it('is idempotent for the same order id', () => {
      const user = seedUser();
      const product = seedTrackedProduct({ stockQty: 5 });
      const orderId = randomUUID();
      const payload = {
        id: orderId,
        placed_by_user_id: user.id,
        order_type: 'takeaway' as const,
        total_cents: 500,
        items: [line({ productId: product.id, id: 'line-a' })],
      };

      const first = submitOrder(payload);
      const second = submitOrder(payload);

      expect(first.status).toBe('synced');
      expect(second.status).toBe('already_synced');
      expect(products.getById(product.id)?.stock_qty).toBe(4);
    });

    it('occupies a dine-in table and rejects a second open order on it', () => {
      const user = seedUser();
      const product = seedTrackedProduct();
      const { table } = seedHallAndTable({ tableName: '12' });

      submitOrder({
        id: randomUUID(),
        placed_by_user_id: user.id,
        order_type: 'dine_in',
        table_id: table.id,
        total_cents: 500,
        items: [line({ productId: product.id })],
      });

      expect(diningTables.occupiedMap().get(table.id)).toBeTruthy();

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

    it('deducts recipe ingredients instead of product stock when a recipe exists', () => {
      const user = seedUser();
      const product = seedTrackedProduct({ stockQty: 99, trackQty: true });
      const bun = seedIngredient({ name: 'Bun', unit: 'pcs', stockQty: 20 });
      seedRecipe({
        productId: product.id,
        lines: [{ ingredient_id: bun.id, qty: 1 }],
      });

      submitOrder({
        id: randomUUID(),
        placed_by_user_id: user.id,
        order_type: 'takeaway',
        total_cents: 1000,
        items: [line({ productId: product.id, qty: 3 })],
      });

      expect(ingredients.getById(bun.id)?.stock_qty).toBe(17);
      // Recipe path skips finished-good deduction.
      expect(products.getById(product.id)?.stock_qty).toBe(99);
    });

    it('rejects empty items', () => {
      const user = seedUser();
      expect(() =>
        submitOrder({
          id: randomUUID(),
          placed_by_user_id: user.id,
          total_cents: 0,
          items: [],
        }),
      ).toThrow(/invalid order payload/i);
    });
  });

  describe('updateOrder', () => {
    it('restocks old lines and deducts the new cart', () => {
      const user = seedUser();
      const product = seedTrackedProduct({ stockQty: 10 });
      const orderId = randomUUID();

      submitOrder({
        id: orderId,
        placed_by_user_id: user.id,
        order_type: 'takeaway',
        total_cents: 500,
        items: [line({ productId: product.id, qty: 2, id: 'old-line' })],
      });
      expect(products.getById(product.id)?.stock_qty).toBe(8);

      updateOrder(orderId, {
        total_cents: 1500,
        order_type: 'takeaway',
        note: 'extra',
        items: [line({ productId: product.id, qty: 3, id: 'new-line' })],
      });

      expect(products.getById(product.id)?.stock_qty).toBe(7);
      expect(orders.getById(orderId)?.note).toBe('extra');
      expect(orders.getById(orderId)?.total_cents).toBe(1500);
    });

    it('blocks edit after the customer bill is printed', async () => {
      const user = seedUser();
      const product = seedTrackedProduct();
      const orderId = randomUUID();
      submitOrder({
        id: orderId,
        placed_by_user_id: user.id,
        order_type: 'takeaway',
        total_cents: 500,
        items: [line({ productId: product.id })],
      });

      await applyOrderServiceCharge(orderId, 0);
      expect(orders.getById(orderId)?.printed_at).toBeTruthy();

      expect(() =>
        updateOrder(orderId, {
          total_cents: 500,
          items: [line({ productId: product.id, qty: 2 })],
        }),
      ).toThrow(/cannot edit/i);
    });
  });

  describe('cancelOrder', () => {
    it('marks cancelled and restocks product qty', () => {
      const user = seedUser();
      const product = seedTrackedProduct({ stockQty: 10 });
      const orderId = randomUUID();

      submitOrder({
        id: orderId,
        placed_by_user_id: user.id,
        order_type: 'takeaway',
        total_cents: 1000,
        items: [line({ productId: product.id, qty: 4 })],
      });
      expect(products.getById(product.id)?.stock_qty).toBe(6);

      const cancelled = cancelOrder(orderId, user.id);
      expect(cancelled.status).toBe('cancelled');
      expect(products.getById(product.id)?.stock_qty).toBe(10);
    });

    it('restocks recipe ingredients on cancel', () => {
      const user = seedUser();
      const product = seedTrackedProduct({ stockQty: 50 });
      const cheese = seedIngredient({ name: 'Cheese', unit: 'g', stockQty: 500 });
      seedRecipe({
        productId: product.id,
        lines: [{ ingredient_id: cheese.id, qty: 50 }],
      });
      const orderId = randomUUID();

      submitOrder({
        id: orderId,
        placed_by_user_id: user.id,
        order_type: 'takeaway',
        total_cents: 500,
        items: [line({ productId: product.id, qty: 2 })],
      });
      expect(ingredients.getById(cheese.id)?.stock_qty).toBe(400);

      cancelOrder(orderId, user.id);
      expect(ingredients.getById(cheese.id)?.stock_qty).toBe(500);
    });

    it('frees an occupied dine-in table', () => {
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

      cancelOrder(orderId, user.id);
      expect(diningTables.occupiedMap().has(table.id)).toBe(false);
    });
  });

  describe('pay flow', () => {
    it('requires printed bill before mark paid, then sets payment_status', async () => {
      const user = seedUser();
      const product = seedTrackedProduct();
      const orderId = randomUUID();

      submitOrder({
        id: orderId,
        placed_by_user_id: user.id,
        order_type: 'takeaway',
        total_cents: 500,
        items: [line({ productId: product.id })],
      });

      expect(() => markOrderPaid(orderId)).toThrow(/print the customer bill/i);

      const billed = await applyOrderServiceCharge(orderId, 100);
      expect(billed.order.service_charge_cents).toBe(100);
      expect(billed.order.total_cents).toBe(600);
      expect(billed.order.printed_at).toBeTruthy();

      const paid = markOrderPaid(orderId);
      expect(paid.payment_status).toBe('paid');
      expect(paid.paid_at).toBeTruthy();
    });

    it('rejects pay / charge on cancelled orders', async () => {
      const user = seedUser();
      const product = seedTrackedProduct();
      const orderId = randomUUID();
      submitOrder({
        id: orderId,
        placed_by_user_id: user.id,
        order_type: 'takeaway',
        total_cents: 500,
        items: [line({ productId: product.id })],
      });
      cancelOrder(orderId, user.id);

      await expect(applyOrderServiceCharge(orderId, 0)).rejects.toThrow(/cancelled/i);
      expect(() => markOrderPaid(orderId)).toThrow(/cancelled/i);
    });

    it('still bills the order when customer print fails', async () => {
      const { printCustomerBill } = await import('../src/services/printService');
      vi.mocked(printCustomerBill).mockRejectedValueOnce(
        new Error('Configured printer "POS-80" was not found. Available: PDF'),
      );

      const user = seedUser();
      const product = seedTrackedProduct();
      const orderId = randomUUID();
      submitOrder({
        id: orderId,
        placed_by_user_id: user.id,
        order_type: 'takeaway',
        total_cents: 500,
        items: [line({ productId: product.id })],
      });

      const billed = await applyOrderServiceCharge(orderId, 50);
      expect(billed.printed).toBe(false);
      expect(billed.print_error).toMatch(/not found/i);
      expect(billed.order.printed_at).toBeTruthy();
      expect(billed.order.service_charge_cents).toBe(50);

      const paid = markOrderPaid(orderId);
      expect(paid.payment_status).toBe('paid');
    });
  });
});
