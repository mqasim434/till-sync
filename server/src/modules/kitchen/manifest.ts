import type { ModuleManifest } from '../registry';

/** Kitchen display — routes added in Phase 6. */
export const kitchenManifest: ModuleManifest = {
  id: 'kitchen',
  name: 'Kitchen display',
  dependsOn: ['core'],
};
