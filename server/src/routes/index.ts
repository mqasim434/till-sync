import type { FastifyInstance } from 'fastify';
import { settings } from '../core/db';
import { attachAuth } from '../core/middleware/auth';
import {
  getEnabledModules,
  resolveEnabledModules,
  setEnabledModules,
} from '../core/modules';
import { authRoutes } from '../core/routes/auth';
import { categoryRoutes } from '../core/routes/categories';
import { dailyReportRoutes } from '../core/routes/dailyReport';
import { orderRoutes } from '../core/routes/orders';
import { productRoutes } from '../core/routes/products';
import { settingsRoutes } from '../core/routes/settings';
import { userRoutes } from '../core/routes/users';
import { getManifest, MODULE_CATALOG } from '../modules/registry';

/** Bump when clients must detect an outdated host and force restart. */
export const API_VERSION = 7;

const LEGACY_FEATURE_FLAGS = [
  'mark-paid',
  'payment-status',
  'service-charge',
  'host-discovery',
  'ingredient-stock',
  'recipes',
  'expenses',
] as const;

async function registerCoreRoutes(app: FastifyInstance): Promise<void> {
  await app.register(authRoutes);
  await app.register(userRoutes);
  await app.register(productRoutes);
  await app.register(categoryRoutes);
  await app.register(orderRoutes);
  await app.register(dailyReportRoutes);
  await app.register(settingsRoutes);
}

export async function registerRoutes(app: FastifyInstance): Promise<void> {
  const enabled = resolveEnabledModules();
  setEnabledModules(enabled);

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
    features: [...LEGACY_FEATURE_FLAGS, ...getEnabledModules()],
    modules: getEnabledModules(),
    time: new Date().toISOString(),
  }));

  await registerCoreRoutes(app);

  // Register optional modules in catalog order (dependencies already resolved into enabled set).
  for (const manifest of MODULE_CATALOG) {
    if (manifest.id === 'core' || manifest.reserved) continue;
    if (!enabled.includes(manifest.id)) continue;
    if (!manifest.register) continue;
    const depsOk = manifest.dependsOn.every((d) => enabled.includes(d) || d === 'core');
    if (!depsOk) {
      app.log.warn({ module: manifest.id, dependsOn: manifest.dependsOn }, 'skipping module — unmet dependsOn');
      continue;
    }
    await manifest.register(app);
    app.log.info({ module: manifest.id }, 'module routes registered');
  }

  // Touch catalog so reserved entries stay referenced for Phase 4 license UI.
  void getManifest;
}
