import type { ModuleManifest } from '../registry';
import { reportsRoutes } from './routes';

export const reportsManifest: ModuleManifest = {
  id: 'reports',
  name: 'Sales and analytics',
  dependsOn: ['core'],
  async register(app) {
    await app.register(reportsRoutes);
  },
};
