import type { ModuleManifest } from '../registry';
import { migrateStaffDb } from './db';
import { staffRoutes } from './routes';

export const staffManifest: ModuleManifest = {
  id: 'staff',
  name: 'Staff and payroll',
  dependsOn: ['core'],
  migrate: migrateStaffDb,
  async register(app) {
    await app.register(staffRoutes);
  },
};
