/** Pinned portable Node for Windows counter packages. */
export const BUNDLED_NODE_VERSION = '22.14.0';

export const ANDROID_APPS = [
  { id: 'waiter', module: 'waiter', dir: 'apps/waiter', label: 'Waiter' },
  { id: 'kitchen', module: 'kitchen', dir: 'apps/kitchen', label: 'Kitchen' },
  {
    id: 'hall_display',
    module: 'hall_display',
    dir: 'apps/hall_display',
    label: 'Hall display',
  },
] as const;

export type AndroidAppId = (typeof ANDROID_APPS)[number]['id'];
