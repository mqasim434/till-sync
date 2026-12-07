import { createPrivateKey, generateKeyPairSync, sign } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import Fastify from 'fastify';
import { canonicalise, licensePayloadBytes } from '../src/core/license/canonical';
import { setLicensePublicKeyPemForTests } from '../src/core/license/publicKey';
import { verifyLicenseObject } from '../src/core/license/verify';
import { activateLicense, loadLicenseFromDisk } from '../src/core/license/licenseService';
import { devices } from '../src/core/db';
import { resolveEnabledModules, setEnabledModules } from '../src/core/modules';
import { registerErrorHandler } from '../src/core/middleware/errorHandler';
import { registerRoutes } from '../src/routes';
import { resetTransactionalData, seedUser } from './helpers/fixtures';

const ALL_MODULES =
  'core,waiter,tables,kitchen,hall_display,inventory,staff,expenses,reports';


function signLicense(
  body: Record<string, unknown>,
  privatePem: string,
): Record<string, unknown> {
  const payload = licensePayloadBytes(body);
  const key = createPrivateKey(privatePem);
  const signature = sign(null, payload, key).toString('base64');
  return { ...body, signature };
}

describe('license canonical / verify', () => {
  it('canonicalises with sorted keys and no whitespace', () => {
    expect(canonicalise({ b: 1, a: { d: 2, c: 3 } })).toBe('{"a":{"c":3,"d":2},"b":1}');
  });

  it('verifies a signed license and rejects tampering', () => {
    const { privateKey, publicKey } = generateKeyPairSync('ed25519');
    const privatePem = privateKey.export({ type: 'pkcs8', format: 'pem' }).toString();
    const publicPem = publicKey.export({ type: 'spki', format: 'pem' }).toString();
    setLicensePublicKeyPemForTests(publicPem);

    const body = {
      license_id: 'TS-TEST',
      client_id: 't',
      business_name: 'Test',
      issued_at: '2026-01-01T00:00:00Z',
      valid_until: null,
      trial: false,
      plan: 'offline_lan',
      max_devices: 8,
      modules: ['core', 'waiter'],
      branding: { name: 'Test', phone: '', address: '' },
    };
    const signed = signLicense(body, privatePem);
    expect(verifyLicenseObject(signed).ok).toBe(true);

    const tampered = { ...signed, business_name: 'Hacked' };
    const bad = verifyLicenseObject(tampered);
    expect(bad.ok).toBe(false);
  });
});

describe('license host behaviour', () => {
  const { privateKey, publicKey } = generateKeyPairSync('ed25519');
  const privatePem = privateKey.export({ type: 'pkcs8', format: 'pem' }).toString();
  const publicPem = publicKey.export({ type: 'spki', format: 'pem' }).toString();
  let prevNodeEnv: string | undefined;
  let prevModules: string | undefined;

  beforeEach(() => {
    setLicensePublicKeyPemForTests(publicPem);
    prevNodeEnv = process.env.NODE_ENV;
    prevModules = process.env.TILLSYNC_MODULES;
    delete process.env.TILLSYNC_MODULES;
    process.env.NODE_ENV = 'test';
    const licensePath = path.join(path.dirname(process.env.TILLSYNC_DB_PATH!), 'license.json');
    if (fs.existsSync(licensePath)) fs.unlinkSync(licensePath);
    resetTransactionalData();
    loadLicenseFromDisk();
  });

  afterEach(() => {
    setLicensePublicKeyPemForTests(null);
    process.env.NODE_ENV = 'development';
    process.env.TILLSYNC_MODULES = prevModules ?? ALL_MODULES;
    setEnabledModules(resolveEnabledModules(process.env.TILLSYNC_MODULES));
    void prevNodeEnv;
  });

  it('starts unlicensed without a file (core only)', () => {
    const loaded = loadLicenseFromDisk();
    expect(loaded.state).toBe('unlicensed');
    expect(loaded.modules).toEqual(['core']);
  });

  it('marks support_expired vs trial_expired from valid_until', () => {
    const past = '2020-01-01T00:00:00Z';
    const support = activateLicense(
      signLicense(
        {
          license_id: 'TS-SUP',
          client_id: 'c',
          business_name: 'Cafe',
          issued_at: '2019-01-01T00:00:00Z',
          valid_until: past,
          trial: false,
          plan: 'offline_lan',
          max_devices: 2,
          modules: ['core', 'waiter'],
          branding: { name: 'Cafe', phone: '', address: '' },
        },
        privatePem,
      ),
    );
    expect(support.ok).toBe(true);
    if (support.ok) expect(support.state).toBe('support_expired');

    const trial = activateLicense(
      signLicense(
        {
          license_id: 'TS-TRIAL',
          client_id: 'c',
          business_name: 'Cafe',
          issued_at: '2019-01-01T00:00:00Z',
          valid_until: past,
          trial: true,
          plan: 'offline_lan',
          max_devices: 2,
          modules: ['core', 'waiter'],
          branding: { name: 'Cafe', phone: '', address: '' },
        },
        privatePem,
      ),
    );
    expect(trial.ok).toBe(true);
    if (trial.ok) expect(trial.state).toBe('trial_expired');
  });

  it('upload [core,waiter] hides other module routes', async () => {
    const admin = seedUser({ name: 'Admin', role: 'admin' });
    const app = Fastify();
    registerErrorHandler(app);
    await registerRoutes(app);
    await app.ready();

    const floorBefore = await app.inject({ method: 'GET', url: '/api/floor' });
    expect(floorBefore.statusCode).toBe(404);

    const license = signLicense(
      {
        license_id: 'TS-CW',
        client_id: 'c',
        business_name: 'Cafe',
        issued_at: '2026-01-01T00:00:00Z',
        valid_until: null,
        trial: false,
        plan: 'offline_lan',
        max_devices: 8,
        modules: ['core', 'waiter'],
        branding: { name: 'Cafe', phone: '', address: '' },
      },
      privatePem,
    );

    const uploaded = await app.inject({
      method: 'POST',
      url: '/api/license',
      headers: { 'x-user-id': admin.id, 'x-user-role': 'admin' },
      payload: license,
    });
    expect(uploaded.statusCode).toBe(200);

    const floor = await app.inject({ method: 'GET', url: '/api/floor' });
    expect(floor.statusCode).toBe(404);
    const inventory = await app.inject({ method: 'GET', url: '/api/ingredients' });
    expect(inventory.statusCode).toBe(404);
    const summary = await app.inject({ method: 'GET', url: '/api/analytics/summary' });
    expect(summary.statusCode).toBe(404);

    const health = await app.inject({ method: 'GET', url: '/api/health' });
    expect(health.json().modules).toEqual(expect.arrayContaining(['core', 'waiter']));
    expect(health.json().modules).not.toContain('tables');

    await app.close();
  });

  it('ninth device gets DEVICE_LIMIT with max_devices 8', () => {
    const license = signLicense(
      {
        license_id: 'TS-8',
        client_id: 'c',
        business_name: 'Cafe',
        issued_at: '2026-01-01T00:00:00Z',
        valid_until: null,
        trial: false,
        plan: 'offline_lan',
        max_devices: 8,
        modules: ['core', 'waiter'],
        branding: { name: 'Cafe', phone: '', address: '' },
      },
      privatePem,
    );
    const activated = activateLicense(license);
    expect(activated.ok).toBe(true);

    for (let i = 0; i < 8; i++) {
      const r = devices.touch({
        deviceId: `dev-${i}`,
        app: 'waiter',
        maxDevices: 8,
      });
      expect(r.ok).toBe(true);
    }
    const ninth = devices.touch({
      deviceId: 'dev-8',
      app: 'waiter',
      maxDevices: 8,
    });
    expect(ninth.ok).toBe(false);
    if (!ninth.ok) expect(ninth.code).toBe('DEVICE_LIMIT');
  });
});
