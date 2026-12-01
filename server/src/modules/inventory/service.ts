import { randomUUID } from 'node:crypto';
import {
  ingredientMovements,
  ingredients,
  products,
  recipes,
  stockMovements,
} from '../../core/db/index';
import type { OrderItem, RecipeView } from '../../types';
import { broadcast } from '../../core/ws/broadcast';

type SaleLine = Pick<OrderItem, 'product_id' | 'qty' | 'variant_name'>;

function emitIngredient(updated: { id: string; stock_qty: number }): void {
  broadcast({ type: 'ingredient.stock.updated', ingredient_id: updated.id, new_qty: updated.stock_qty });
}

function emitProductStock(updated: { id: string; stock_qty: number }): void {
  broadcast({ type: 'stock.updated', product_id: updated.id, new_qty: updated.stock_qty });
  const product = products.getById(updated.id);
  if (product) broadcast({ type: 'catalog.updated', product });
}

function applyIngredientDelta(opts: {
  ingredientId: string;
  delta: number;
  reason: string;
  orderId: string | null;
  note?: string | null;
  createdAt: string;
}): void {
  const { inserted } = ingredientMovements.insertIdempotent({
    id: randomUUID(),
    ingredient_id: opts.ingredientId,
    delta: opts.delta,
    reason: opts.reason,
    order_id: opts.orderId,
    note: opts.note ?? null,
    created_at: opts.createdAt,
  });
  if (!inserted) return;
  const updated = ingredients.applyDelta(opts.ingredientId, opts.delta);
  if (updated) emitIngredient(updated);
}

function applyProductDelta(opts: {
  productId: string;
  delta: number;
  reason: string;
  orderId: string | null;
  createdAt: string;
}): void {
  const { inserted } = stockMovements.insertIdempotent({
    id: randomUUID(),
    product_id: opts.productId,
    delta: opts.delta,
    reason: opts.reason,
    order_id: opts.orderId,
    created_at: opts.createdAt,
  });
  if (!inserted) return;
  const updated = products.applyStockDelta(opts.productId, opts.delta);
  if (updated) emitProductStock(updated);
}

function consumeRecipe(
  recipe: RecipeView,
  soldQty: number,
  sign: 1 | -1,
  reason: string,
  orderId: string,
  createdAt: string,
): void {
  for (const line of recipe.lines) {
    const delta = sign * Math.abs(line.qty) * Math.abs(soldQty);
    applyIngredientDelta({
      ingredientId: line.ingredient_id,
      delta,
      reason,
      orderId,
      createdAt,
    });
  }
}

/**
 * Apply stock effects for order lines.
 * - Products with a matching recipe deduct/restock ingredients.
 * - Otherwise, if track_qty is on, adjust finished-good product stock.
 */
export function applyOrderLineStock(opts: {
  items: SaleLine[];
  orderId: string;
  /** Positive for restock, negative for sale. */
  sign: 1 | -1;
  reason: string;
  createdAt?: string;
}): void {
  const createdAt = opts.createdAt ?? new Date().toISOString();
  for (const item of opts.items) {
    const qty = Math.abs(item.qty);
    if (qty <= 0) continue;
    const recipe = recipes.resolveForSale(item.product_id, item.variant_name);
    if (recipe && recipe.lines.length > 0) {
      consumeRecipe(recipe, qty, opts.sign, opts.reason, opts.orderId, createdAt);
      continue;
    }
    const catalog = products.getById(item.product_id);
    if (!catalog || catalog.track_qty === 0) continue;
    applyProductDelta({
      productId: item.product_id,
      delta: opts.sign * qty,
      reason: opts.reason,
      orderId: opts.orderId,
      createdAt,
    });
  }
}

export function receiveIngredientStock(opts: {
  ingredientId: string;
  delta: number;
  note?: string | null;
  reason?: string;
}): { ingredient: NonNullable<ReturnType<typeof ingredients.getById>> } {
  if (!Number.isFinite(opts.delta) || opts.delta === 0) {
    throw new Error('Quantity change must be a non-zero number');
  }
  const existing = ingredients.getById(opts.ingredientId);
  if (!existing) throw new Error('Ingredient not found');
  const reason = opts.reason ?? (opts.delta > 0 ? 'receive' : 'adjust');
  applyIngredientDelta({
    ingredientId: opts.ingredientId,
    delta: opts.delta,
    reason,
    orderId: null,
    note: opts.note ?? null,
    createdAt: new Date().toISOString(),
  });
  const ingredient = ingredients.getById(opts.ingredientId);
  if (!ingredient) throw new Error('Ingredient not found');
  broadcast({ type: 'ingredients.updated', ingredients: ingredients.list(true) });
  return { ingredient };
}

export function setIngredientStock(opts: {
  ingredientId: string;
  stockQty: number;
  note?: string | null;
}): { ingredient: NonNullable<ReturnType<typeof ingredients.getById>> } {
  if (!Number.isFinite(opts.stockQty) || opts.stockQty < 0) {
    throw new Error('Stock quantity must be zero or greater');
  }
  const existing = ingredients.getById(opts.ingredientId);
  if (!existing) throw new Error('Ingredient not found');
  const delta = opts.stockQty - existing.stock_qty;
  if (delta !== 0) {
    applyIngredientDelta({
      ingredientId: opts.ingredientId,
      delta,
      reason: 'adjust',
      orderId: null,
      note: opts.note ?? null,
      createdAt: new Date().toISOString(),
    });
  }
  const ingredient = ingredients.getById(opts.ingredientId);
  if (!ingredient) throw new Error('Ingredient not found');
  broadcast({ type: 'ingredients.updated', ingredients: ingredients.list(true) });
  return { ingredient };
}

export function receiveProductStock(opts: {
  productId: string;
  delta: number;
  note?: string | null;
}): { product: NonNullable<ReturnType<typeof products.getById>> } {
  if (!Number.isFinite(opts.delta) || opts.delta === 0) {
    throw new Error('Quantity change must be a non-zero number');
  }
  const existing = products.getById(opts.productId);
  if (!existing || existing.deleted === 1) throw new Error('Product not found');
  const reason = opts.delta > 0 ? 'receive' : 'adjust';
  applyProductDelta({
    productId: opts.productId,
    delta: Math.trunc(opts.delta),
    reason,
    orderId: null,
    createdAt: new Date().toISOString(),
  });
  const product = products.getById(opts.productId);
  if (!product) throw new Error('Product not found');
  return { product };
}

export function setProductStock(opts: {
  productId: string;
  stockQty: number;
  note?: string | null;
}): { product: NonNullable<ReturnType<typeof products.getById>> } {
  if (!Number.isFinite(opts.stockQty) || opts.stockQty < 0) {
    throw new Error('Stock quantity must be zero or greater');
  }
  const existing = products.getById(opts.productId);
  if (!existing || existing.deleted === 1) throw new Error('Product not found');
  const next = Math.floor(opts.stockQty);
  const delta = next - existing.stock_qty;
  if (delta !== 0) {
    applyProductDelta({
      productId: opts.productId,
      delta,
      reason: 'adjust',
      orderId: null,
      createdAt: new Date().toISOString(),
    });
  }
  const product = products.getById(opts.productId);
  if (!product) throw new Error('Product not found');
  return { product };
}
