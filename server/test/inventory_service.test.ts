import { beforeEach, describe, expect, it } from 'vitest';
import { randomUUID } from 'node:crypto';
import { ingredientMovements, ingredients, products, recipes } from '../src/core/db';
import {
  applyOrderLineStock,
  receiveIngredientStock,
  receiveProductStock,
  setIngredientStock,
  setProductStock,
} from '../src/modules/inventory/service';
import {
  ingredientBody,
  inventoryAdjustBody,
  inventorySetQtyBody,
} from '../src/modules/inventory/routes';
import { Limits } from '../src/validation/limits';
import {
  resetTransactionalData,
  seedIngredient,
  seedRecipe,
  seedTrackedProduct,
} from './helpers/fixtures';

describe('receiveIngredientStock / setIngredientStock', () => {
  beforeEach(() => {
    resetTransactionalData();
  });

  it('receives positive stock and records a movement', () => {
    const flour = seedIngredient({ name: 'Flour', unit: 'g', stockQty: 1000 });
    const { ingredient } = receiveIngredientStock({
      ingredientId: flour.id,
      delta: 500,
      note: 'delivery',
    });
    expect(ingredient.stock_qty).toBe(1500);
    expect(ingredients.getById(flour.id)?.stock_qty).toBe(1500);

    const moves = ingredientMovements.listRecent(5);
    expect(moves.some((m) => m.ingredient_id === flour.id && m.delta === 500 && m.reason === 'receive')).toBe(
      true,
    );
  });

  it('allows negative adjust deltas', () => {
    const oil = seedIngredient({ name: 'Oil', unit: 'ml', stockQty: 2000 });
    const { ingredient } = receiveIngredientStock({
      ingredientId: oil.id,
      delta: -250,
      note: 'spoilage',
    });
    expect(ingredient.stock_qty).toBe(1750);
    const moves = ingredientMovements.listRecent(5);
    expect(moves.some((m) => m.delta === -250 && m.reason === 'adjust')).toBe(true);
  });

  it('rejects zero / non-finite receive deltas and missing ingredients', () => {
    const flour = seedIngredient({ stockQty: 10 });
    expect(() => receiveIngredientStock({ ingredientId: flour.id, delta: 0 })).toThrow(
      /non-zero/i,
    );
    expect(() => receiveIngredientStock({ ingredientId: flour.id, delta: Number.NaN })).toThrow(
      /non-zero/i,
    );
    expect(() => receiveIngredientStock({ ingredientId: 'missing', delta: 1 })).toThrow(
      /not found/i,
    );
  });

  it('setIngredientStock sets absolute qty via an adjust delta', () => {
    const bun = seedIngredient({ name: 'Bun', unit: 'pcs', stockQty: 40 });
    const { ingredient } = setIngredientStock({
      ingredientId: bun.id,
      stockQty: 25,
      note: 'count',
    });
    expect(ingredient.stock_qty).toBe(25);
    const moves = ingredientMovements.listRecent(5);
    expect(moves.some((m) => m.delta === -15 && m.reason === 'adjust')).toBe(true);
  });

  it('setIngredientStock no-ops when qty unchanged', () => {
    const bun = seedIngredient({ name: 'Bun2', unit: 'pcs', stockQty: 10 });
    const before = ingredientMovements.listRecent(20).length;
    setIngredientStock({ ingredientId: bun.id, stockQty: 10 });
    expect(ingredientMovements.listRecent(20).length).toBe(before);
  });

  it('rejects negative absolute stock', () => {
    const bun = seedIngredient({ stockQty: 5 });
    expect(() => setIngredientStock({ ingredientId: bun.id, stockQty: -1 })).toThrow(
      /zero or greater/i,
    );
  });

  it('clamps ingredient receive that would go below zero', () => {
    const oil = seedIngredient({ name: 'OilClamp', unit: 'ml', stockQty: 100 });
    const { ingredient } = receiveIngredientStock({
      ingredientId: oil.id,
      delta: -250,
    });
    expect(ingredient.stock_qty).toBe(0);
  });
});

describe('receiveProductStock / setProductStock', () => {
  beforeEach(() => {
    resetTransactionalData();
  });

  it('receives product unit stock', () => {
    const drink = seedTrackedProduct({ stockQty: 4, trackQty: true });
    const { product } = receiveProductStock({ productId: drink.id, delta: 6 });
    expect(product.stock_qty).toBe(10);
  });

  it('sets absolute product stock', () => {
    const drink = seedTrackedProduct({ stockQty: 4, trackQty: true });
    const { product } = setProductStock({ productId: drink.id, stockQty: 12 });
    expect(product.stock_qty).toBe(12);
  });
});

describe('applyOrderLineStock with recipes / track_qty', () => {
  beforeEach(() => {
    resetTransactionalData();
  });

  it('deducts recipe ingredients scaled by sold qty', () => {
    const product = seedTrackedProduct({ stockQty: 99 });
    const cheese = seedIngredient({ name: 'Cheese', unit: 'g', stockQty: 500 });
    seedRecipe({
      productId: product.id,
      lines: [{ ingredient_id: cheese.id, qty: 40 }],
    });

    applyOrderLineStock({
      items: [{ product_id: product.id, qty: 3, variant_name: null }],
      orderId: randomUUID(),
      sign: -1,
      reason: 'sale',
    });

    expect(ingredients.getById(cheese.id)?.stock_qty).toBe(380);
    expect(products.getById(product.id)?.stock_qty).toBe(99);
  });

  it('restocks ingredients on positive sign', () => {
    const product = seedTrackedProduct();
    const bun = seedIngredient({ name: 'Bun', unit: 'pcs', stockQty: 10 });
    seedRecipe({
      productId: product.id,
      lines: [{ ingredient_id: bun.id, qty: 1 }],
    });

    applyOrderLineStock({
      items: [{ product_id: product.id, qty: 2, variant_name: null }],
      orderId: randomUUID(),
      sign: 1,
      reason: 'cancel',
    });
    expect(ingredients.getById(bun.id)?.stock_qty).toBe(12);
  });

  it('uses variant recipe when variant_name matches', () => {
    const variantId = 'v-large';
    const product = seedTrackedProduct({
      variants: [{ id: variantId, name: 'Large', price_cents: 800 }],
    });
    const dough = seedIngredient({ name: 'Dough', unit: 'g', stockQty: 1000 });
    recipes.replaceForProduct(product.id, [
      {
        variant_id: variantId,
        lines: [{ ingredient_id: dough.id, qty: 200 }],
      },
      {
        variant_id: null,
        lines: [{ ingredient_id: dough.id, qty: 100 }],
      },
    ]);

    applyOrderLineStock({
      items: [{ product_id: product.id, qty: 1, variant_name: 'Large' }],
      orderId: randomUUID(),
      sign: -1,
      reason: 'sale',
    });
    expect(ingredients.getById(dough.id)?.stock_qty).toBe(800);
  });

  it('falls back to product stock when no recipe', () => {
    const product = seedTrackedProduct({ stockQty: 10, trackQty: true });
    applyOrderLineStock({
      items: [{ product_id: product.id, qty: 3, variant_name: null }],
      orderId: randomUUID(),
      sign: -1,
      reason: 'sale',
    });
    expect(products.getById(product.id)?.stock_qty).toBe(7);
  });

  it('skips finished-good stock when track_qty is off and no recipe', () => {
    const product = seedTrackedProduct({ stockQty: 10, trackQty: false });
    applyOrderLineStock({
      items: [{ product_id: product.id, qty: 3, variant_name: null }],
      orderId: randomUUID(),
      sign: -1,
      reason: 'sale',
    });
    expect(products.getById(product.id)?.stock_qty).toBe(10);
  });

  it('clamps product stock at zero on oversell', () => {
    const product = seedTrackedProduct({ stockQty: 2, trackQty: true });
    applyOrderLineStock({
      items: [{ product_id: product.id, qty: 5, variant_name: null }],
      orderId: randomUUID(),
      sign: -1,
      reason: 'sale',
    });
    expect(products.getById(product.id)?.stock_qty).toBe(0);
  });

  it('clamps ingredient stock at zero on oversell', () => {
    const product = seedTrackedProduct({ stockQty: 99 });
    const cheese = seedIngredient({ name: 'CheeseClamp', unit: 'g', stockQty: 30 });
    seedRecipe({
      productId: product.id,
      lines: [{ ingredient_id: cheese.id, qty: 40 }],
    });
    applyOrderLineStock({
      items: [{ product_id: product.id, qty: 2, variant_name: null }],
      orderId: randomUUID(),
      sign: -1,
      reason: 'sale',
    });
    expect(ingredients.getById(cheese.id)?.stock_qty).toBe(0);
  });
});

describe('inventory Zod bodies', () => {
  it('rejects over-long notes and negative set-qty', () => {
    expect(
      inventoryAdjustBody.safeParse({
        delta: 1,
        note: 'x'.repeat(Limits.inventoryNote + 1),
      }).success,
    ).toBe(false);
    expect(inventorySetQtyBody.safeParse({ stock_qty: -1 }).success).toBe(false);
    expect(ingredientBody.safeParse({ name: 'Salt', unit: 'g' }).success).toBe(true);
    expect(
      ingredientBody.safeParse({
        name: 'x'.repeat(Limits.ingredientName + 1),
        unit: 'g',
      }).success,
    ).toBe(false);
  });
});
