import type { ModuleManifest } from '../registry';
import { migrateTablesDb } from './db';
import { floorRoutes } from './routes';

export const tablesManifest: ModuleManifest = {
  id: 'tables',
  name: 'Halls and tables',
  dependsOn: ['core'],
  migrate: migrateTablesDb,
  wsEvents: ['floor.updated'],
  async register(app) {
    await app.register(floorRoutes);
  },
};
