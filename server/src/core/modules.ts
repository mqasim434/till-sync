import { getManifest, MODULE_CATALOG } from '../modules/registry';

/**
 * Expand a list of module ids with dependencies. Always includes `core`.
 * Skips unknown and reserved ids.
 */
export function resolveEnabledModules(raw?: string | null | string[]): string[] {
  const requested = Array.isArray(raw)
    ? raw
    : (raw ?? '')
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

function initialEnabled(): Set<string> {
  if (process.env.NODE_ENV === 'development' && process.env.TILLSYNC_MODULES !== undefined) {
    return new Set(resolveEnabledModules(process.env.TILLSYNC_MODULES));
  }
  // Production / unlicensed default until licenseService.loadLicenseFromDisk() runs.
  return new Set(['core']);
}

let enabled = initialEnabled();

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
