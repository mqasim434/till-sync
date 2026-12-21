import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { randomUUID } from 'node:crypto';
import { products } from '../db/db';
import { HttpError } from '../middleware/errorHandler';
import { requireAdmin } from '../middleware/auth';
import { broadcast } from '../ws/broadcast';
import { Limits } from '../validation/limits';

export const productUpsertBody = z.object({
  id: z.string().uuid().optional(),
  name: z.string().min(1).max(Limits.productName),
  price_cents: z.number().int().nonnegative(),
  /** Optional: omit to preserve existing qty (stock is managed on Stock tab). */
  stock_qty: z.number().int().nonnegative().optional(),
  category: z.string().max(Limits.categoryName).nullable().optional(),
  description: z.string().max(Limits.orderNote).nullable().optional(),
  image_url: z.string().max(Limits.imageUrl).nullable().optional(),
  available: z.boolean().optional(),
  track_qty: z.boolean().optional(),
  sort_order: z.number().int().nonnegative().optional(),
  variants: z
    .array(
      z.object({
        id: z.string().min(1),
        name: z.string().min(1).max(Limits.variantName),
        price_cents: z.number().int().nonnegative(),
      }),
    )
    .optional(),
});

const productReorderBody = z.object({
  ordered_ids: z.array(z.string().uuid()).min(1),
});

export const productRoutes: FastifyPluginAsync = async (app) => {
  app.get('/api/products', async (_request, reply) => {
    return reply.send({ products: products.list() });
  });

  app.post('/api/products/reorder', async (request, reply) => {
    requireAdmin(request);
    const body = productReorderBody.parse(request.body);
    const list = products.reorder(body.ordered_ids);
    broadcast({ type: 'catalog.reordered', products: list });
    return reply.send({ products: list });
  });

  app.post('/api/products', async (request, reply) => {
    requireAdmin(request);
    const body = productUpsertBody.parse(request.body);
    const now = new Date().toISOString();
    const id = body.id ?? randomUUID();
    const existing = products.getById(id);
    const saved = products.upsert({
      id,
      name: body.name,
      sku: null,
      price_cents: body.price_cents,
      stock_qty: body.stock_qty ?? existing?.stock_qty ?? 0,
      category: body.category ?? null,
      description: body.description ?? null,
      image_url: body.image_url ?? null,
      available: body.available === false ? 0 : 1,
      track_qty: body.track_qty === false ? 0 : 1,
      variants: body.variants ? JSON.stringify(body.variants) : null,
      sort_order: body.sort_order ?? existing?.sort_order,
      updated_at: now,
    });
    broadcast({ type: 'catalog.updated', product: saved });
    broadcast({ type: 'stock.updated', product_id: saved.id, new_qty: saved.stock_qty });
    return reply.send({ product: saved });
  });

  app.delete('/api/products/:id', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    if (!products.remove(id)) {
      throw new HttpError(404, 'Product not found');
    }
    broadcast({ type: 'catalog.deleted', product_id: id });
    return reply.send({ ok: true, product_id: id });
  });
};
