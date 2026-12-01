import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { ingredients, products, recipes } from '../../core/db/index';
import { HttpError } from '../../core/middleware/errorHandler';
import { requireAdmin, requireAuth } from '../../core/middleware/auth';
import {
  receiveIngredientStock,
  receiveProductStock,
  setIngredientStock,
  setProductStock,
} from './service';
import { broadcast } from '../../core/ws/broadcast';
import { Limits } from '../../validation/limits';

const unitEnum = z.enum(['g', 'ml', 'pcs']);

export const ingredientBody = z.object({
  id: z.string().trim().min(1).optional(),
  name: z.string().trim().min(1).max(Limits.ingredientName),
  unit: unitEnum,
  stock_qty: z.number().finite().optional(),
  low_stock_qty: z.number().finite().min(0).optional(),
  active: z.boolean().optional(),
});

export const inventoryAdjustBody = z.object({
  delta: z.number().finite(),
  note: z.string().trim().max(Limits.inventoryNote).optional().nullable(),
});

export const inventorySetQtyBody = z.object({
  stock_qty: z.number().finite().min(0),
  note: z.string().trim().max(Limits.inventoryNote).optional().nullable(),
});

const recipeLineBody = z.object({
  ingredient_id: z.string().trim().min(1),
  qty: z.number().finite().positive(),
});

const recipeDefBody = z.object({
  variant_id: z.string().trim().min(1).nullable().optional(),
  lines: z.array(recipeLineBody).min(1),
});

const recipesBody = z.object({
  recipes: z.array(recipeDefBody),
});

function emitIngredients(): void {
  broadcast({ type: 'ingredients.updated', ingredients: ingredients.list(true) });
}

export const inventoryRoutes: FastifyPluginAsync = async (app) => {
  app.get('/api/ingredients', async (request, reply) => {
    requireAuth(request);
    const q = request.query as { all?: string };
    const includeInactive = q.all === '1' || q.all === 'true';
    return reply.send({ ingredients: ingredients.list(includeInactive) });
  });

  app.post('/api/ingredients', async (request, reply) => {
    requireAdmin(request);
    const body = ingredientBody.parse(request.body);
    const clash = ingredients.getByName(body.name);
    if (clash && clash.id !== body.id) {
      throw new HttpError(409, 'An ingredient with that name already exists');
    }
    const isUpdate = Boolean(body.id && ingredients.getById(body.id));
    // Client may send a new UUID on create (stock screen); allow insert with that id.
    const saved = ingredients.upsert({
      id: body.id,
      name: body.name,
      unit: body.unit,
      stock_qty: body.stock_qty,
      low_stock_qty: body.low_stock_qty,
      active: body.active === false ? 0 : 1,
    });
    emitIngredients();
    return reply.status(isUpdate ? 200 : 201).send({ ingredient: saved });
  });

  app.post('/api/ingredients/:id/receive', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    const body = inventoryAdjustBody.parse(request.body);
    try {
      const result = receiveIngredientStock({
        ingredientId: id,
        delta: body.delta,
        note: body.note,
      });
      return reply.send(result);
    } catch (e) {
      throw new HttpError(400, e instanceof Error ? e.message : String(e));
    }
  });

  app.post('/api/ingredients/:id/set-qty', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    const body = inventorySetQtyBody.parse(request.body);
    try {
      const result = setIngredientStock({
        ingredientId: id,
        stockQty: body.stock_qty,
        note: body.note,
      });
      return reply.send(result);
    } catch (e) {
      throw new HttpError(400, e instanceof Error ? e.message : String(e));
    }
  });

  app.post('/api/products/:id/receive', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    const body = inventoryAdjustBody.parse(request.body);
    try {
      const result = receiveProductStock({
        productId: id,
        delta: body.delta,
        note: body.note,
      });
      return reply.send(result);
    } catch (e) {
      throw new HttpError(400, e instanceof Error ? e.message : String(e));
    }
  });

  app.post('/api/products/:id/set-qty', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    const body = inventorySetQtyBody.parse(request.body);
    try {
      const result = setProductStock({
        productId: id,
        stockQty: body.stock_qty,
        note: body.note,
      });
      return reply.send(result);
    } catch (e) {
      throw new HttpError(400, e instanceof Error ? e.message : String(e));
    }
  });

  app.get('/api/recipes', async (request, reply) => {
    requireAuth(request);
    return reply.send({ recipes: recipes.listAll() });
  });

  app.get('/api/products/:id/recipes', async (request, reply) => {
    requireAuth(request);
    const { id } = request.params as { id: string };
    if (!products.getById(id)) throw new HttpError(404, 'Product not found');
    return reply.send({ recipes: recipes.listByProduct(id) });
  });

  app.put('/api/products/:id/recipes', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    if (!products.getById(id)) throw new HttpError(404, 'Product not found');
    const body = recipesBody.parse(request.body);
    for (const def of body.recipes) {
      for (const line of def.lines) {
        if (!ingredients.getById(line.ingredient_id)) {
          throw new HttpError(400, `Unknown ingredient: ${line.ingredient_id}`);
        }
      }
    }
    const saved = recipes.replaceForProduct(
      id,
      body.recipes.map((r) => ({
        variant_id: r.variant_id ?? null,
        lines: r.lines,
      })),
    );
    broadcast({ type: 'recipes.updated', product_id: id, recipes: saved });
    return reply.send({ recipes: saved });
  });
};
