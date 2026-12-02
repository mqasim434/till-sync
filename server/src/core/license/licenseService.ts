import fs from 'node:fs';
import path from 'node:path';
import { getDbPath, settings } from '../db';
import { MODULE_CATALOG } from '../../modules/registry';
import { resolveEnabledModules, setEnabledModules } from '../modules';
import type { LicenseFile } from './schema';
import { verifyLicenseObject } from './verify';

export type LicenseState =
  | 'unlicensed'
  | 'active'
  | 'support_expired'
  | 'trial_expired';

export type ModuleCatalogState = 'active' | 'not_in_license' | 'reserved';

let currentLicense: LicenseFile | null = null;
let currentState: LicenseState = 'unlicensed';
let brandingSeeded = false;

export function getLicenseFilePath(): string {
  return path.join(path.dirname(getDbPath()), 'license.json');
}

export function getLicenseState(): LicenseState {
  return currentState;
}

export function getCurrentLicense(): LicenseFile | null {
  return currentLicense;
}

export function isTrialExpired(): boolean {
  return currentState === 'trial_expired';
}

function computeState(license: LicenseFile | null): LicenseState {
  if (!license) return 'unlicensed';
  if (!license.valid_until) return 'active';
  const until = Date.parse(license.valid_until);
  if (!Number.isFinite(until) || Date.now() <= until) return 'active';
  return license.trial ? 'trial_expired' : 'support_expired';
}

function modulesFromLicense(license: LicenseFile | null): string[] {
  if (!license) return ['core'];
  return resolveEnabledModules(license.modules.join(','));
}

/**
 * Resolve which modules are active.
 * - NODE_ENV=development + TILLSYNC_MODULES → env wins (Phase 3 DX).
 * - Else valid license modules (or core-only when unlicensed).
 */
export function computeEnabledModulesFromLicense(): string[] {
  // Phase 3 DX: env override only in development.
  if (process.env.NODE_ENV === 'development' && process.env.TILLSYNC_MODULES !== undefined) {
    return resolveEnabledModules(process.env.TILLSYNC_MODULES);
  }
  return modulesFromLicense(currentLicense);
}

function applyEnabledModules(): string[] {
  const enabled = computeEnabledModulesFromLicense();
  setEnabledModules(enabled);
  return enabled;
}

export function seedBrandingIfEmpty(license: LicenseFile): void {
  if (brandingSeeded) return;
  const current = settings.get();
  const patch: Partial<ReturnType<typeof settings.get>> = {};
  if (!current.restaurant_name || current.restaurant_name === 'TillSync') {
    patch.restaurant_name = license.branding.name || license.business_name;
  }
  if (!current.contact_phone) {
    patch.contact_phone = license.branding.phone ?? '';
  }
  if (!current.address) {
    patch.address = license.branding.address ?? '';
  }
  if (Object.keys(patch).length > 0) {
    settings.set(patch);
  }
  brandingSeeded = true;
}

export function loadLicenseFromDisk(): {
  state: LicenseState;
  modules: string[];
  license: LicenseFile | null;
} {
  brandingSeeded = false;
  currentLicense = null;
  currentState = 'unlicensed';

  const filePath = getLicenseFilePath();
  if (fs.existsSync(filePath)) {
    try {
      const raw = JSON.parse(fs.readFileSync(filePath, 'utf8')) as unknown;
      const result = verifyLicenseObject(raw);
      if (result.ok) {
        currentLicense = result.license;
        currentState = computeState(result.license);
        seedBrandingIfEmpty(result.license);
      } else {
        console.warn('[license] invalid license file ignored:', result.error);
      }
    } catch (err) {
      console.warn('[license] failed to read license file:', err);
    }
  }

  const modules = applyEnabledModules();
  return { state: currentState, modules, license: currentLicense };
}

export type ActivateLicenseResult = {
  ok: true;
  state: LicenseState;
  modules: string[];
  restart_required: boolean;
  license: LicenseFile;
} | {
  ok: false;
  error: string;
};

/** Verify, persist, and apply a license upload. */
export function activateLicense(raw: unknown): ActivateLicenseResult {
  const result = verifyLicenseObject(raw);
  if (!result.ok) return { ok: false, error: result.error };

  const before = new Set(computeEnabledModulesFromLicense());
  currentLicense = result.license;
  currentState = computeState(result.license);
  fs.writeFileSync(getLicenseFilePath(), `${JSON.stringify(result.license, null, 2)}\n`);
  seedBrandingIfEmpty(result.license);
  const modules = applyEnabledModules();
  const after = new Set(modules);

  // Routes are gated dynamically; restart only if newly enabled modules need a cold register
  // (we always register all module plugins at boot now, so restart is usually false).
  let restart_required = false;
  for (const id of after) {
    if (!before.has(id)) {
      // Newly unlocked — already registered at boot with enable gating.
      void id;
    }
  }
  for (const id of before) {
    if (!after.has(id)) {
      // Locked — gating returns 404 immediately.
      void id;
    }
  }
  restart_required = false;

  return {
    ok: true,
    state: currentState,
    modules,
    restart_required,
    license: result.license,
  };
}

export function getLicenseSummary(devicesUsed: number): Record<string, unknown> {
  const license = currentLicense;
  return {
    license_id: license?.license_id ?? null,
    business_name: license?.business_name ?? null,
    plan: license?.plan ?? null,
    modules: computeEnabledModulesFromLicense(),
    max_devices: license?.max_devices ?? 1,
    valid_until: license?.valid_until ?? null,
    trial: license?.trial ?? false,
    state: currentState,
    devices_used: devicesUsed,
  };
}

export function getModulesCatalog(): Array<{
  id: string;
  name: string;
  dependsOn: string[];
  reserved?: boolean;
  state: ModuleCatalogState;
}> {
  const enabled = new Set(computeEnabledModulesFromLicense());
  const licensed = new Set(currentLicense?.modules ?? ['core']);
  return MODULE_CATALOG.map((m) => {
    let state: ModuleCatalogState;
    if (m.reserved) state = 'reserved';
    else if (enabled.has(m.id) || (m.id === 'core' && enabled.has('core'))) state = 'active';
    else if (currentState === 'unlicensed' || !licensed.has(m.id)) state = 'not_in_license';
    else state = 'not_in_license';
    // Dependency-only modules pulled in should show active if enabled.
    if (!m.reserved && enabled.has(m.id)) state = 'active';
    return {
      id: m.id,
      name: m.name,
      dependsOn: m.dependsOn,
      reserved: m.reserved,
      state,
    };
  });
}
