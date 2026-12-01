import type { FastifyInstance } from 'fastify';
import type Database from 'better-sqlite3';

export type ModuleManifest = {
  id: string;
  name: string;
  dependsOn: string[];
  reserved?: boolean;
  register?(app: FastifyInstance): Promise<void>;
  migrate?(db: Database.Database): void;
  wsEvents?: string[];
};

import { expensesManifest } from './expenses/manifest';
import { hallDisplayManifest } from './hall_display/manifest';
import { inventoryManifest } from './inventory/manifest';
import { kitchenManifest } from './kitchen/manifest';
import { reportsManifest } from './reports/manifest';
import { staffManifest } from './staff/manifest';
import { tablesManifest } from './tables/manifest';
import { waiterManifest } from './waiter/manifest';

/** Full catalog from docs/TILLSYNC_MODULAR_REFACTOR.md §2. */
export const MODULE_CATALOG: ModuleManifest[] = [
  {
    id: 'core',
    name: 'Core POS',
    dependsOn: [],
  },
  waiterManifest,
  tablesManifest,
  kitchenManifest,
  hallDisplayManifest,
  inventoryManifest,
  staffManifest,
  expensesManifest,
  reportsManifest,
  {
    id: 'rider',
    name: 'Rider app',
    dependsOn: ['core'],
    reserved: true,
  },
  {
    id: 'online_ordering',
    name: 'Customer ordering',
    dependsOn: ['core'],
    reserved: true,
  },
  {
    id: 'tax_pra',
    name: 'PRA tax',
    dependsOn: ['core'],
    reserved: true,
  },
  {
    id: 'tax_fbr',
    name: 'FBR tax',
    dependsOn: ['core'],
    reserved: true,
  },
  {
    id: 'tax_zatca',
    name: 'ZATCA tax',
    dependsOn: ['core'],
    reserved: true,
  },
];

export function getManifest(id: string): ModuleManifest | undefined {
  return MODULE_CATALOG.find((m) => m.id === id);
}
