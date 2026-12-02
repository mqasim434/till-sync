import type { FastifyReply, FastifyRequest } from 'fastify';
import { users } from '../db/index';
import { HttpError } from './errorHandler';
import type { UserRole } from '../../types';

export interface AuthContext {
  userId: string;
  role: UserRole;
  name: string;
}

declare module 'fastify' {
  interface FastifyRequest {
    auth?: AuthContext;
  }
}

export async function attachAuth(request: FastifyRequest): Promise<void> {
  const userId = header(request, 'x-user-id');
  const role = header(request, 'x-user-role') as UserRole | undefined;
  if (!userId || !role) return;
  const user = users.getById(userId);
  if (!user || !user.active) return;
  request.auth = { userId: user.id, role: user.role, name: user.name };
}

export function requireAuth(request: FastifyRequest): AuthContext {
  if (!request.auth) {
    throw new HttpError(401, 'Authentication required');
  }
  return request.auth;
}

export function requireAdmin(request: FastifyRequest): AuthContext {
  const auth = requireAuth(request);
  if (auth.role !== 'admin') {
    throw new HttpError(403, 'Admin only');
  }
  return auth;
}

/** Kitchen display staff or admin. */
export function requireKitchenAccess(request: FastifyRequest): AuthContext {
  const auth = requireAuth(request);
  if (auth.role !== 'kitchen' && auth.role !== 'admin') {
    throw new HttpError(403, 'Kitchen access only');
  }
  return auth;
}

/** Block kitchen-role users from non-kitchen APIs. */
export function rejectKitchenOnlyRoutes(request: FastifyRequest): void {
  if (!request.auth || request.auth.role !== 'kitchen') return;
  const path = request.url.split('?')[0] ?? '';
  const allowed =
    path.startsWith('/api/kitchen') ||
    path === '/api/health' ||
    path === '/api/auth/login' ||
    path.startsWith('/api/modules') ||
    path.startsWith('/api/license') ||
    (path === '/api/settings' && request.method === 'GET');
  if (!allowed) {
    throw new HttpError(403, 'Kitchen staff can only use kitchen routes');
  }
}

export function sendForbidden(reply: FastifyReply): FastifyReply {
  return reply.status(403).send({ error: 'Admin only' });
}

function header(request: FastifyRequest, name: string): string | undefined {
  const value = request.headers[name];
  return typeof value === 'string' && value.length > 0 ? value : undefined;
}
