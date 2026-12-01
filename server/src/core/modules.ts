import { getManifest, MODULE_CATALOG } from '../modules/registry';

const NON_RESERVED_IDS = MODULE_CATALOG.filter((m) => !m.reserved).map((m) => m.id);

/**
 * Resolve enabled modules from TILLSYNC_MODULES (comma-separated ids).
 * Default = all non-reserved. Always includes `core`. Validates dependsOn.
 */
export function resolveEnabledModules(raw?: string | null): string[] {
  const source =
    raw !== undefined && raw !== null
      ? raw
      : process.env.TILLSYNC_MODULES !== undefined
        ? process.env.TILLSYNC_MODULES
        : NON_RESERVED_IDS.join(',');

  const requested = source
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);

  const ids = new Set<string>(['core']);
  for (const id of requested) {
    const manifest = getManifest(id);
    if (!manifest) continue;
    if (manifest.reserved) continue;
    ids.add(id);
  }

  // Pull in dependencies.
  let changed = true;
  while (changed) {
    changed = false;
    for (const id of [...ids]) {
      const manifest = getManifest(id);
      if (!manifest) continue;
      for (const dep of manifest.dependsOn) {
        if (!ids.has(dep)) {
          ids.add(dep);
          changed = true;
        }
      }
    }
  }

  for (const id of [...ids]) {
    const manifest = getManifest(id);
    if (!manifest) {
      ids.delete(id);
      continue;
    }
    if (manifest.dependsOn.some((d) => !ids.has(d))) {
      ids.delete(id);
    }
  }

  return [...ids];
}

let enabled = new Set<string>(resolveEnabledModules());

export function setEnabledModules(ids: string[]): void {
  enabled = new Set(ids.includes('core') ? ids : ['core', ...ids]);
}

export function getEnabledModules(): string[] {
  return [...enabled];
}

export function isModuleEnabled(id: string): boolean {
  return enabled.has(id);
}

/** Soft guard for core code that touches an optional module. */
export function requireModule(id: string): boolean {
  return isModuleEnabled(id);
}
