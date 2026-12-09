import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import type { PublicUser } from '../../types';
import { users } from '../db/index';
import { requireAdmin } from '../middleware/auth';
import { HttpError } from '../middleware/errorHandler';
import { broadcast } from '../ws/broadcast';
import { Limits } from '../../validation/limits';

const allowedModulesSchema = z.array(z.string().min(1)).nullable().optional();

export const userCreateBody = z.object({
  name: z.string().min(1).max(Limits.userName),
  pin: z.string().min(Limits.pinMin).max(Limits.pinMax),
  role: z.enum(['admin', 'waiter', 'kitchen']).default('waiter'),
  allowed_modules: allowedModulesSchema,
});

export const userPatchBody = z.object({
  name: z.string().min(1).max(Limits.userName).optional(),
  pin: z.string().min(Limits.pinMin).max(Limits.pinMax).optional(),
  role: z.enum(['admin', 'waiter', 'kitchen']).optional(),
  active: z.boolean().optional(),
  allowed_modules: allowedModulesSchema,
});

function parseAllowedModules(raw: string | null | undefined): string[] | null {
  if (raw == null || raw === '') return null;
  try {
    const parsed = JSON.parse(raw) as unknown;
    if (!Array.isArray(parsed)) return null;
    return parsed.filter((x): x is string => typeof x === 'string' && x.length > 0);
  } catch {
    return null;
  }
}

/** Public user with allowed_modules as array (or null). */
export function publicUserJson(
  user: PublicUser | (PublicUser & { pin_hash?: string }),
): Record<string, unknown> {
  const { allowed_modules: raw, pin_hash: _pin, ...rest } = user as PublicUser & {
    pin_hash?: string;
  };
  return {
    ...rest,
    allowed_modules: parseAllowedModules(raw),
  };
}

function emitUsersUpdated(): void {
  broadcast({
    type: 'users.updated',
    users: users.listWithHashes().map((u) => ({
      ...u,
      allowed_modules: parseAllowedModules(u.allowed_modules),
    })),
  });
}

export const userRoutes: FastifyPluginAsync = async (app) => {
  app.get('/api/users', async (request, reply) => {
    requireAdmin(request);
    return reply.send({ users: users.list().map(publicUserJson) });
  });

  app.post('/api/users', async (request, reply) => {
    requireAdmin(request);
    const body = userCreateBody.parse(request.body);
    const existing = users.getByName(body.name);
    if (existing) {
      // Soft-deleted / deactivated login: reactivate with the new PIN + role
      // instead of forcing the admin to invent a different name.
      if (existing.active === 0) {
        const updated = users.update(existing.id, {
          name: body.name,
          pin: body.pin,
          role: body.role,
          active: 1,
          allowed_modules: body.allowed_modules,
        });
        if (!updated) {
          throw new HttpError(404, 'User not found');
        }
        emitUsersUpdated();
        return reply.status(200).send({ user: publicUserJson(updated) });
      }
      throw new HttpError(
        409,
        `A ${existing.role} named “${existing.name}” already exists — pick a different name`,
      );
    }
    const created = users.insert({
      name: body.name,
      pin: body.pin,
      role: body.role,
      allowed_modules: body.allowed_modules,
    });
    emitUsersUpdated();
    return reply.status(201).send({ user: publicUserJson(created) });
  });

  app.patch('/api/users/:id', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    const body = userPatchBody.parse(request.body);
    const updated = users.update(id, {
      name: body.name,
      pin: body.pin,
      role: body.role,
      active: body.active === undefined ? undefined : body.active ? 1 : 0,
      allowed_modules: body.allowed_modules,
    });
    if (!updated) {
      throw new HttpError(404, 'User not found');
    }
    emitUsersUpdated();
    return reply.send({ user: publicUserJson(updated) });
  });
};
