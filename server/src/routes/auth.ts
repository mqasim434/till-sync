import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import bcrypt from 'bcrypt';
import { users } from '../db/db';
import { HttpError } from '../middleware/errorHandler';
import { requireAuth } from '../middleware/auth';
import { Limits } from '../validation/limits';

export const loginBody = z.object({
  name: z.string().min(1).max(Limits.userName),
  pin: z.string().min(Limits.pinMin).max(Limits.pinMax),
});

export const authRoutes: FastifyPluginAsync = async (app) => {
  app.post('/api/auth/login', async (request, reply) => {
    const body = loginBody.parse(request.body);
    const user = users.getByName(body.name);
    if (!user) {
      throw new HttpError(401, 'Invalid name or PIN');
    }
    if (!user.active) {
      throw new HttpError(401, 'Account is inactive');
    }
    const ok = await bcrypt.compare(body.pin, user.pin_hash);
    if (!ok) {
      throw new HttpError(401, 'Invalid name or PIN');
    }
    return reply.send({ user_id: user.id, name: user.name, role: user.role });
  });

  app.get('/api/auth/cache', async (request, reply) => {
    requireAuth(request);
    return reply.send({ users: users.listWithHashes() });
  });
};
