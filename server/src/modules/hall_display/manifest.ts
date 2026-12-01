import type { ModuleManifest } from '../registry';

/** Hall order display — depends on kitchen; routes added with kitchen module. */
export const hallDisplayManifest: ModuleManifest = {
  id: 'hall_display',
  name: 'Hall order display',
  dependsOn: ['kitchen'],
};
