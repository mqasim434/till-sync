import { describe, expect, it } from 'vitest';
import { settings } from '../src/core/db';
import { settingsPatchBody } from '../src/core/routes/settings';
import { Limits } from '../src/validation/limits';

describe('settings.set / get', () => {
  it('persists restaurant identity and charge settings', () => {
    const saved = settings.set({
      restaurant_name: 'Test Kitchen',
      contact_phone: '03001234567',
      address: '123 Test Street',
      tax_bps: 500,
      currency: 'PKR',
      service_charge_mode: 'fixed',
      service_charge_bps: 1000,
      customer_printer: 'POS-80',
      kitchen_printer: 'Kitchen-1',
    });

    expect(saved.restaurant_name).toBe('Test Kitchen');
    expect(saved.contact_phone).toBe('03001234567');
    expect(saved.address).toBe('123 Test Street');
    expect(saved.tax_bps).toBe(500);
    expect(saved.service_charge_mode).toBe('fixed');
    expect(saved.service_charge_bps).toBe(1000);

    const loaded = settings.get();
    expect(loaded.restaurant_name).toBe('Test Kitchen');
    expect(loaded.tax_bps).toBe(500);
    expect(loaded.customer_printer).toBe('POS-80');
  });

  it('keeps a stable host_id across reads', () => {
    const a = settings.getHostId();
    const b = settings.getHostId();
    expect(a).toBe(b);
    expect(a.length).toBeGreaterThan(8);
  });
});

describe('settingsPatchBody', () => {
  it('accepts address at max and rejects over (production bug guard)', () => {
    expect(
      settingsPatchBody.safeParse({ address: 'x'.repeat(Limits.address) }).success,
    ).toBe(true);
    expect(
      settingsPatchBody.safeParse({ address: 'x'.repeat(Limits.address + 1) }).success,
    ).toBe(false);
  });

  it('enforces tax_bps and service_charge_bps ranges', () => {
    expect(settingsPatchBody.safeParse({ tax_bps: 0 }).success).toBe(true);
    expect(settingsPatchBody.safeParse({ tax_bps: 5000 }).success).toBe(true);
    expect(settingsPatchBody.safeParse({ tax_bps: 5001 }).success).toBe(false);
    expect(settingsPatchBody.safeParse({ service_charge_bps: 10000 }).success).toBe(true);
    expect(settingsPatchBody.safeParse({ service_charge_bps: 10001 }).success).toBe(false);
  });

  it('accepts known currencies only', () => {
    expect(settingsPatchBody.safeParse({ currency: 'PKR' }).success).toBe(true);
    expect(settingsPatchBody.safeParse({ currency: 'XYZ' }).success).toBe(false);
  });
});
