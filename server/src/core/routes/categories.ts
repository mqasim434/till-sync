import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { categories } from '../db/index';
import { HttpError } from '../middleware/errorHandler';
import { requireAdmin, requireAuth } from '../middleware/auth';
import { broadcast } from '../ws/broadcast';
import { Limits } from '../../validation/limits';

export const categoryNameBody = z.object({
  name: z.string().trim().min(1).max(Limits.categoryName),
  station: z.string().trim().min(1).max(40).nullable().optional(),
});

function emitUpdated(): void {
  broadcast({ type: 'categories.updated', categories: categories.list() });
}

export const categoryRoutes: FastifyPluginAsync = async (app) => {
  app.get('/api/categories', async (request, reply) => {
    requireAuth(request);
    return reply.send({ categories: categories.list() });
  });

  app.post('/api/categories', async (request, reply) => {
    requireAdmin(request);
    const body = categoryNameBody.parse(request.body);
    if (categories.getByName(body.name)) {
      throw new HttpError(409, 'A category with that name already exists');
    }
    const created = categories.insert(body.name, body.station);
    emitUpdated();
    return reply.status(201).send({ category: created });
  });

  app.patch('/api/categories/:id', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    const body = categoryNameBody.parse(request.body);
    const clash = categories.getByName(body.name);
    if (clash && clash.id !== id) {
      throw new HttpError(409, 'A category with that name already exists');
    }
    const updated = categories.update(id, body.name, body.station);
    if (!updated) {
      throw new HttpError(404, 'Category not found');
    }
    emitUpdated();
    return reply.send({ category: updated });
  });

  app.delete('/api/categories/:id', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    if (!categories.remove(id)) {
      throw new HttpError(404, 'Category not found');
    }
    emitUpdated();
    return reply.send({ ok: true, category_id: id });
  });
};
