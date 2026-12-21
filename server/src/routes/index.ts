import type { FastifyInstance } from 'fastify';
import { settings } from '../db/db';
import { attachAuth } from '../middleware/auth';
import { analyticsRoutes } from './analytics';
import { authRoutes } from './auth';
import { categoryRoutes } from './categories';
import { expenseRoutes } from './expenses';
import { floorRoutes } from './floor';
import { inventoryRoutes } from './inventory';
import { orderRoutes } from './orders';
import { productRoutes } from './products';
import { settingsRoutes } from './settings';
import { staffRoutes } from './staff';
import { userRoutes } from './users';

/** Bump when clients must detect an outdated host and force restart. */
export const API_VERSION = 8;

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
    api_version: API_VERSION,
    host_id: settings.getHostId(),
    features: [
      'mark-paid',
      'payment-status',
      'service-charge',
      'host-discovery',
      'ingredient-stock',
      'recipes',
      'expenses',
      'business-day',
      'product-sort',
    ],
    time: new Date().toISOString(),
  }));

  await app.register(authRoutes);
  await app.register(userRoutes);
  await app.register(productRoutes);
  await app.register(categoryRoutes);
  await app.register(expenseRoutes);
  await app.register(inventoryRoutes);
  await app.register(floorRoutes);
  await app.register(orderRoutes);
  await app.register(analyticsRoutes);
  await app.register(settingsRoutes);
  await app.register(staffRoutes);
}
