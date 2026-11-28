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
  stock_qty: z.number().int(),
  category: z.string().max(Limits.categoryName).nullable().optional(),
  description: z.string().max(Limits.orderNote).nullable().optional(),
  image_url: z.string().max(Limits.imageUrl).nullable().optional(),
  available: z.boolean().optional(),
  track_qty: z.boolean().optional(),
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

export const productRoutes: FastifyPluginAsync = async (app) => {
  app.get('/api/products', async (_request, reply) => {
    return reply.send({ products: products.list() });
  });

  app.post('/api/products', async (request, reply) => {
    requireAdmin(request);
    const body = productUpsertBody.parse(request.body);
    const now = new Date().toISOString();
    const saved = products.upsert({
      id: body.id ?? randomUUID(),
      name: body.name,
      sku: null,
      price_cents: body.price_cents,
      stock_qty: body.stock_qty,
      category: body.category ?? null,
      description: body.description ?? null,
      image_url: body.image_url ?? null,
      available: body.available === false ? 0 : 1,
      track_qty: body.track_qty === false ? 0 : 1,
      variants: body.variants ? JSON.stringify(body.variants) : null,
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
