import type { ModuleManifest } from '../registry';
import { migrateKitchenDb } from './db';
import { kitchenRoutes } from './routes';

export const kitchenManifest: ModuleManifest = {
  id: 'kitchen',
  name: 'Kitchen display',
  dependsOn: ['core'],
  migrate: migrateKitchenDb,
  wsEvents: ['order.kitchen'],
  async register(app) {
    await app.register(kitchenRoutes);
  },
};
