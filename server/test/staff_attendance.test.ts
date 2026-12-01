import { beforeEach, describe, expect, it } from 'vitest';
import { attendance, employees } from '../src/core/db';
import { employeeBody } from '../src/modules/staff/routes';
import { Limits } from '../src/validation/limits';
import { resetTransactionalData } from './helpers/fixtures';

describe('employees + attendance', () => {
  beforeEach(() => {
    resetTransactionalData();
  });

  it('creates and updates an employee without exposing fingerprint template', () => {
    const created = employees.create({
      name: 'Ayesha',
      phone: '03001112233',
      job_title: 'Waiter',
      joining_date: '2024-01-15',
      notes: 'eve shift',
    });
    expect(created.name).toBe('Ayesha');
    expect(created.fingerprint_enrolled).toBe(false);
    expect((created as { fingerprint_template?: string }).fingerprint_template).toBeUndefined();

    const updated = employees.update(created.id, { job_title: 'Captain', active: true });
    expect(updated.job_title).toBe('Captain');
    expect(employees.list(true).some((e) => e.id === created.id)).toBe(true);
  });

  it('enrolls fingerprint and punches check-in then check-out', () => {
    const emp = employees.create({
      name: 'Bilal',
      joining_date: '2023-06-01',
    });
    employees.enrollFingerprint(emp.id, 'fp-template-bilal');

    const checkIn = attendance.punchByTemplate('fp-template-bilal');
    expect(checkIn.check_in_at).toBeTruthy();
    expect(checkIn.check_out_at).toBeNull();
    expect(checkIn.worked_minutes).toBe(0);

    const checkOut = attendance.punchEmployee(emp.id);
    expect(checkOut.check_out_at).toBeTruthy();
    expect(checkOut.worked_minutes).toBeGreaterThanOrEqual(0);

    expect(() => attendance.punchEmployee(emp.id)).toThrow(/already completed/i);
  });

  it('rejects unknown fingerprint and inactive employees', () => {
    expect(() => attendance.punchByTemplate('nope')).toThrow(/not recognized/i);

    const emp = employees.create({ name: 'Inactive', joining_date: '2020-01-01' });
    employees.update(emp.id, { active: false });
    expect(() => attendance.punchEmployee(emp.id)).toThrow(/not found or inactive/i);
  });

  it('prevents duplicate fingerprint enrollment', () => {
    const a = employees.create({ name: 'One', joining_date: '2020-01-01' });
    const b = employees.create({ name: 'Two', joining_date: '2020-01-01' });
    employees.enrollFingerprint(a.id, 'shared-fp');
    expect(() => employees.enrollFingerprint(b.id, 'shared-fp')).toThrow(/already enrolled/i);
  });

  it('employeeBody enforces string caps', () => {
    expect(
      employeeBody.safeParse({
        name: 'x'.repeat(Limits.staffName),
        joining_date: '2020-01-01',
      }).success,
    ).toBe(true);
    expect(
      employeeBody.safeParse({
        name: 'x'.repeat(Limits.staffName + 1),
        joining_date: '2020-01-01',
      }).success,
    ).toBe(false);
  });
});
