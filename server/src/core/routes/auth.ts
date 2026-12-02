import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { users } from '../db/index';
import { requireAuth } from '../middleware/auth';
import { authenticateUser } from '../services/authService';
import { publicUserJson } from './users';
import { Limits } from '../../validation/limits';

export const loginBody = z.object({
  name: z.string().min(1).max(Limits.userName),
  pin: z.string().min(Limits.pinMin).max(Limits.pinMax),
});

export const authRoutes: FastifyPluginAsync = async (app) => {
  app.post('/api/auth/login', async (request, reply) => {
    const body = loginBody.parse(request.body);
    const result = await authenticateUser(body.name, body.pin);
    return reply.send(result);
  });

  app.get('/api/auth/cache', async (request, reply) => {
    requireAuth(request);
    return reply.send({
      users: users.listWithHashes().map((u) => ({
        ...publicUserJson(u),
        pin_hash: u.pin_hash,
      })),
    });
  });
};
