import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { users } from '../db/db';
import { requireAdmin } from '../middleware/auth';
import { HttpError } from '../middleware/errorHandler';
import { broadcast } from '../ws/broadcast';

const createBody = z.object({
  name: z.string().min(1).max(80),
  pin: z.string().min(4).max(8),
  role: z.enum(['admin', 'waiter']).default('waiter'),
});

const patchBody = z.object({
  name: z.string().min(1).max(80).optional(),
  pin: z.string().min(4).max(8).optional(),
  role: z.enum(['admin', 'waiter']).optional(),
  active: z.boolean().optional(),
});

function emitUsersUpdated(): void {
  broadcast({ type: 'users.updated', users: users.listWithHashes() });
}

export const userRoutes: FastifyPluginAsync = async (app) => {
  app.get('/api/users', async (request, reply) => {
    requireAdmin(request);
    return reply.send({ users: users.list() });
  });

  app.post('/api/users', async (request, reply) => {
    requireAdmin(request);
    const body = createBody.parse(request.body);
    if (users.getByName(body.name)) {
      throw new HttpError(409, 'A user with that name already exists');
    }
    const created = users.insert({ name: body.name, pin: body.pin, role: body.role });
    emitUsersUpdated();
    return reply.status(201).send({ user: created });
  });

  app.patch('/api/users/:id', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    const body = patchBody.parse(request.body);
    const updated = users.update(id, {
      name: body.name,
      pin: body.pin,
      role: body.role,
      active: body.active === undefined ? undefined : body.active ? 1 : 0,
    });
    if (!updated) {
      throw new HttpError(404, 'User not found');
    }
    emitUsersUpdated();
    return reply.send({ user: updated });
  });
};
