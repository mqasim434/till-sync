import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { diningTables, getFloorPlan, halls } from '../../core/db/index';
import { HttpError } from '../../core/middleware/errorHandler';
import { requireAdmin, requireAuth } from '../../core/middleware/auth';
import { broadcast } from '../../core/ws/broadcast';
import { Limits } from '../../validation/limits';

function emitFloor(): void {
  broadcast({ type: 'floor.updated', floor: getFloorPlan() });
}

export const hallBody = z.object({
  name: z.string().trim().min(1).max(Limits.hallName),
  active: z.boolean().optional(),
});

export const tableBody = z.object({
  hall_id: z.string().min(1),
  name: z.string().trim().min(1).max(Limits.diningTableName),
  active: z.boolean().optional(),
});

export const tablePatchBody = z.object({
  hall_id: z.string().min(1).optional(),
  name: z.string().trim().min(1).max(Limits.diningTableName).optional(),
  active: z.boolean().optional(),
});

export const floorRoutes: FastifyPluginAsync = async (app) => {
  app.get('/api/floor', async (request, reply) => {
    requireAuth(request);
    return reply.send(getFloorPlan());
  });

  app.post('/api/halls', async (request, reply) => {
    requireAdmin(request);
    const body = hallBody.parse(request.body);
    if (halls.getByName(body.name)) {
      throw new HttpError(409, 'A hall with that name already exists');
    }
    const created = halls.insert(body.name);
    if (body.active === false) halls.update(created.id, { active: false });
    emitFloor();
    return reply.status(201).send({ hall: halls.getById(created.id), floor: getFloorPlan() });
  });

  app.patch('/api/halls/:id', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    const body = hallBody.partial().parse(request.body);
    if (body.name) {
      const clash = halls.getByName(body.name);
      if (clash && clash.id !== id) throw new HttpError(409, 'A hall with that name already exists');
    }
    const updated = halls.update(id, body);
    if (!updated) throw new HttpError(404, 'Hall not found');
    emitFloor();
    return reply.send({ hall: updated, floor: getFloorPlan() });
  });

  app.delete('/api/halls/:id', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    if (!halls.remove(id)) throw new HttpError(404, 'Hall not found');
    emitFloor();
    return reply.send({ ok: true, floor: getFloorPlan() });
  });

  app.post('/api/tables', async (request, reply) => {
    requireAdmin(request);
    const body = tableBody.parse(request.body);
    if (diningTables.getByHallAndName(body.hall_id, body.name)) {
      throw new HttpError(409, 'That table already exists in this hall');
    }
    try {
      const created = diningTables.insert(body.hall_id, body.name);
      if (body.active === false) diningTables.update(created.id, { active: false });
      emitFloor();
      return reply.status(201).send({ table: diningTables.getById(created.id), floor: getFloorPlan() });
    } catch (err) {
      throw new HttpError(400, err instanceof Error ? err.message : 'Could not create table');
    }
  });

  app.patch('/api/tables/:id', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    const body = tablePatchBody.parse(request.body);
    const existing = diningTables.getById(id);
    if (!existing) throw new HttpError(404, 'Table not found');
    const hallId = body.hall_id ?? existing.hall_id;
    if (body.name) {
      const clash = diningTables.getByHallAndName(hallId, body.name);
      if (clash && clash.id !== id) throw new HttpError(409, 'That table already exists in this hall');
    }
    try {
      const updated = diningTables.update(id, body);
      emitFloor();
      return reply.send({ table: updated, floor: getFloorPlan() });
    } catch (err) {
      throw new HttpError(400, err instanceof Error ? err.message : 'Could not update table');
    }
  });

  app.delete('/api/tables/:id', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    if (!diningTables.remove(id)) throw new HttpError(404, 'Table not found');
    emitFloor();
    return reply.send({ ok: true, floor: getFloorPlan() });
  });

  app.post('/api/tables/:id/release', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    if (!diningTables.getById(id)) throw new HttpError(404, 'Table not found');
    const result = diningTables.release(id);
    if (!result.released) {
      throw new HttpError(400, 'Table is already free');
    }
    emitFloor();
    return reply.send({ ok: true, order_id: result.order_id, floor: getFloorPlan() });
  });
};
