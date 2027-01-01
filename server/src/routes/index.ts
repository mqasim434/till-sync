import type { FastifyInstance, FastifyPluginAsync } from 'fastify';
import { settings } from '../core/db';
import { attachAuth, rejectKitchenOnlyRoutes } from '../core/middleware/auth';
import { attachDevice } from '../core/middleware/device';
import { getEnabledModules } from '../core/modules';
import { isModuleEnabled } from '../core/modules';
import { loadLicenseFromDisk, getLicenseState } from '../core/license/licenseService';
import { authRoutes } from '../core/routes/auth';
import { categoryRoutes } from '../core/routes/categories';
import { customerRoutes } from '../core/routes/customers';
import { dailyReportRoutes } from '../core/routes/dailyReport';
import { licenseRoutes } from '../core/routes/license';
import { orderRoutes } from '../core/routes/orders';
import { productRoutes } from '../core/routes/products';
import { settingsRoutes } from '../core/routes/settings';
import { userRoutes } from '../core/routes/users';
import { MODULE_CATALOG } from '../modules/registry';
import { readAppVersion } from '../core/version';

/** Bump when clients must detect an outdated host and force restart. */
export const API_VERSION = 12;

const LEGACY_FEATURE_FLAGS = [
  'mark-paid',
  'payment-status',
  'service-charge',
  'host-discovery',
  'ingredient-stock',
  'recipes',
  'expenses',
] as const;

function gatedModule(moduleId: string, plugin: FastifyPluginAsync): FastifyPluginAsync {
  return async (app) => {
    app.addHook('preHandler', async (_request, reply) => {
      if (!isModuleEnabled(moduleId)) {
        return reply.status(404).send({ error: 'Not found' });
      }
    });
    await app.register(plugin);
  };
}

async function registerCoreRoutes(app: FastifyInstance): Promise<void> {
  await app.register(authRoutes);
  await app.register(userRoutes);
  await app.register(productRoutes);
  await app.register(categoryRoutes);
  await app.register(orderRoutes);
  await app.register(customerRoutes);
  await app.register(dailyReportRoutes);
  await app.register(settingsRoutes);
  await app.register(licenseRoutes);
}

export async function registerRoutes(app: FastifyInstance): Promise<void> {
  const loaded = loadLicenseFromDisk();
  app.log.info(
    { license_state: loaded.state, modules: loaded.modules },
    'license loaded',
  );

  app.addHook('preHandler', async (request) => {
    await attachAuth(request);
    await attachDevice(request);
    rejectKitchenOnlyRoutes(request);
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
    version: readAppVersion(),
    api_version: API_VERSION,
    host_id: settings.getHostId(),
    license_state: getLicenseState(),
    features: [...LEGACY_FEATURE_FLAGS, ...getEnabledModules()],
    modules: getEnabledModules(),
    time: new Date().toISOString(),
  }));

  await registerCoreRoutes(app);

  // Always register optional module plugins; gate with isModuleEnabled so license
  // uploads can unlock/lock routes without a host restart.
  for (const manifest of MODULE_CATALOG) {
    if (manifest.id === 'core' || manifest.reserved || !manifest.register) continue;
    await app.register(gatedModule(manifest.id, manifest.register));
    app.log.info({ module: manifest.id }, 'module routes registered (gated)');
  }
}
