import { randomUUID } from 'node:crypto';
import Fastify, { type FastifyInstance } from 'fastify';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { phoneKey } from '../src/core/db/customers';
import { registerErrorHandler } from '../src/core/middleware/errorHandler';
import { registerRoutes } from '../src/routes';
import { resetTransactionalData, seedUser } from './helpers/fixtures';

describe('phoneKey', () => {
  it('treats every way of writing a Pakistani mobile as the same number', () => {
    for (const n of ['+92 300 1234567', '00923001234567', '923001234567', '0300-1234567', '3001234567']) {
      expect(phoneKey(n)).toBe('3001234567');
    }
  });

  it('matches landlines with and without the country code', () => {
    expect(phoneKey('+92 42 35761234')).toBe(phoneKey('042-35761234'));
    expect(phoneKey('+92992123456')).toBe(phoneKey('0992123456'));
  });

  it('keeps foreign numbers whole and returns null for withheld ones', () => {
    expect(phoneKey('+44 20 7946 0958')).toBe('442079460958');
    for (const n of ['', null, undefined, 'Private number']) expect(phoneKey(n)).toBeNull();
  });
});

describe('customers and calls API', () => {
  let app: FastifyInstance;
  let admin: Record<string, string>;
  let waiter: Record<string, string>;

  beforeAll(async () => {
    app = Fastify();
    registerErrorHandler(app);
    await registerRoutes(app);
    await app.ready();
  });
  afterAll(() => app.close());

  beforeEach(() => {
    resetTransactionalData();
    admin = { 'x-user-id': seedUser({ role: 'admin' }).id, 'x-user-role': 'admin' };
    waiter = { 'x-user-id': seedUser({ role: 'waiter' }).id, 'x-user-role': 'waiter' };
  });

  const save = (payload: object) =>
    app.inject({ method: 'POST', url: '/api/customers', headers: admin, payload });
  const call = (payload: object) =>
    app.inject({
      method: 'POST',
      url: '/api/calls',
      headers: admin,
      payload: {
        id: randomUUID(),
        outcome: 'answered',
        started_at: '2027-01-01T10:00:00.000Z',
        ended_at: '2027-01-01T10:02:00.000Z',
        ...payload,
      },
    });

  it('finds a saved caller whatever format the phone reports', async () => {
    await save({ name: 'Ayesha', phone: '0300 1234567' });
    const res = await app.inject({
      method: 'GET',
      url: `/api/customers/lookup?phone=${encodeURIComponent('+923001234567')}`,
      headers: admin,
    });
    expect(res.json().customer.name).toBe('Ayesha');
  });

  it('renames instead of duplicating when the same number is saved again', async () => {
    const first = (await save({ name: 'Ali', phone: '03001234567', notes: 'No onions' })).json();
    const second = (await save({ name: 'Ali Khan', phone: '+923001234567' })).json();
    expect(second.customer.id).toBe(first.customer.id);
    expect(second.customer.notes).toBe('No onions');
    const list = await app.inject({ method: 'GET', url: '/api/customers', headers: admin });
    expect(list.json().customers).toHaveLength(1);
  });

  it('refuses to move a customer onto a number someone else has', async () => {
    await save({ name: 'Ali', phone: '03001111111' });
    const b = (await save({ name: 'Bilal', phone: '03002222222' })).json().customer;
    const res = await save({ id: b.id, name: 'Bilal', phone: '03001111111' });
    expect(res.statusCode).toBe(409);
    expect(res.json().error).toContain('Ali');
  });

  it('searches by name and by number', async () => {
    await save({ name: 'Ali 50%', phone: '03001111111' });
    await save({ name: 'Bilal', phone: '03452222222' });
    const names = async (q: string) =>
      (
        await app.inject({
          method: 'GET',
          url: `/api/customers?q=${encodeURIComponent(q)}`,
          headers: admin,
        })
      )
        .json()
        .customers.map((c: { name: string }) => c.name);
    expect(await names('bil')).toEqual(['Bilal']);
    expect(await names('0345')).toEqual(['Bilal']);
    expect(await names('%')).toEqual(['Ali 50%']);
  });

  it('logs calls once and shows the name after the caller is saved', async () => {
    const id = randomUUID();
    expect((await call({ id, phone: '+923001234567' })).statusCode).toBe(201);
    expect((await call({ id, phone: '+923001234567' })).statusCode).toBe(201);
    expect((await call({ outcome: 'missed', phone: null })).statusCode).toBe(201);
    await save({ name: 'Ayesha', phone: '03001234567' });
    const calls = (await app.inject({ method: 'GET', url: '/api/calls', headers: admin })).json().calls;
    expect(calls).toHaveLength(2);
    expect(calls.find((c: { id: string }) => c.id === id).customer_name).toBe('Ayesha');
    expect(calls.find((c: { id: string }) => c.id !== id).customer_name).toBeNull();
  });

  it('rejects blank names, numbers without digits, and non-admins', async () => {
    expect((await save({ name: ' ', phone: '0300' })).statusCode).toBe(400);
    expect((await save({ name: 'X', phone: 'abc' })).statusCode).toBe(400);
    for (const url of ['/api/customers', '/api/calls', '/api/customers/lookup?phone=1']) {
      expect((await app.inject({ method: 'GET', url, headers: waiter })).statusCode).toBe(403);
      expect((await app.inject({ method: 'GET', url })).statusCode).toBe(401);
    }
  });
});
