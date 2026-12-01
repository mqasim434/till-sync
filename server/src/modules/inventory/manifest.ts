import type { ModuleManifest } from '../registry';
import { migrateInventoryDb } from './db';
import { inventoryRoutes } from './routes';

export const inventoryManifest: ModuleManifest = {
  id: 'inventory',
  name: 'Stock and recipes',
  dependsOn: ['core'],
  migrate: migrateInventoryDb,
  wsEvents: ['ingredients.updated', 'ingredient.stock.updated'],
  async register(app) {
    await app.register(inventoryRoutes);
  },
};
