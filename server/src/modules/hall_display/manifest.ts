import type { ModuleManifest } from '../registry';
import { migrateHallDisplayDb } from './db';
import { hallDisplayRoutes } from './routes';

/** Hall order display — depends on kitchen; customer-facing order queue. */
export const hallDisplayManifest: ModuleManifest = {
  id: 'hall_display',
  name: 'Hall order display',
  dependsOn: ['kitchen'],
  migrate: migrateHallDisplayDb,
  wsEvents: ['order.kitchen'],
  async register(app) {
    await app.register(hallDisplayRoutes);
  },
};
