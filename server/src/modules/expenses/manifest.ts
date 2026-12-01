import type { ModuleManifest } from '../registry';
import { migrateExpensesDb } from './db';
import { expenseRoutes } from './routes';

export const expensesManifest: ModuleManifest = {
  id: 'expenses',
  name: 'Expenses',
  dependsOn: ['core'],
  migrate: migrateExpensesDb,
  async register(app) {
    await app.register(expenseRoutes);
  },
};
