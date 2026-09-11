import type { FastifyInstance } from 'fastify';
import { attachAuth } from '../middleware/auth';
import { analyticsRoutes } from './analytics';
import { authRoutes } from './auth';
import { categoryRoutes } from './categories';
import { orderRoutes } from './orders';
import { productRoutes } from './products';
import { settingsRoutes } from './settings';
import { userRoutes } from './users';

export async function registerRoutes(app: FastifyInstance): Promise<void> {
  app.addHook('preHandler', async (request) => {
    await attachAuth(request);
  });

  app.get('/', async () => ({
    ok: true,
    service: 'tillsync-host',
    health: '/api/health',
    ws: '/ws',
  }));

  app.get('/api/health', async () => ({
    ok: true,
    service: 'tillsync-host',
    time: new Date().toISOString(),
  }));

  await app.register(authRoutes);
  await app.register(userRoutes);
  await app.register(productRoutes);
  await app.register(categoryRoutes);
  await app.register(orderRoutes);
  await app.register(analyticsRoutes);
  await app.register(settingsRoutes);
}
