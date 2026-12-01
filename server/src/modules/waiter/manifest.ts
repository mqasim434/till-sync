import type { ModuleManifest } from '../registry';

/** Waiter app module — routes live in core (auth/orders); license gates the Flutter app. */
export const waiterManifest: ModuleManifest = {
  id: 'waiter',
  name: 'Waiter app',
  dependsOn: ['core'],
};
