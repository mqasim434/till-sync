import { beforeEach, describe, expect, it } from 'vitest';
import bcrypt from 'bcrypt';
import type { FastifyRequest } from 'fastify';
import { users } from '../src/core/db';
import { attachAuth, requireAdmin, requireAuth } from '../src/core/middleware/auth';
import { HttpError } from '../src/core/middleware/errorHandler';
import { authenticateUser } from '../src/core/services/authService';
import { loginBody } from '../src/core/routes/auth';
import { userCreateBody, userPatchBody } from '../src/core/routes/users';
import { Limits } from '../src/validation/limits';
import { resetTransactionalData, seedUser } from './helpers/fixtures';

describe('authenticateUser', () => {
  beforeEach(() => {
    resetTransactionalData();
  });

  it('returns user_id / name / role for a valid PIN', async () => {
    const created = seedUser({ name: 'Ali', role: 'waiter' });
    const result = await authenticateUser('Ali', '1234');
    expect(result).toEqual({
      user_id: created.id,
      name: 'Ali',
      role: 'waiter',
      allowed_modules: null,
    });
  });

  it('is case-insensitive on name lookup', async () => {
    seedUser({ name: 'Sara' });
    const result = await authenticateUser('sara', '1234');
    expect(result.name).toBe('Sara');
  });

  it('rejects wrong PIN with the same message as unknown user', async () => {
    seedUser({ name: 'Ali' });
    await expect(authenticateUser('Ali', '9999')).rejects.toMatchObject({
      statusCode: 401,
      message: 'Invalid name or PIN',
    });
    await expect(authenticateUser('Nobody', '1234')).rejects.toMatchObject({
      statusCode: 401,
      message: 'Invalid name or PIN',
    });
  });

  it('rejects inactive accounts', async () => {
    const created = seedUser({ name: 'Old' });
    users.update(created.id, { active: 0 });
    await expect(authenticateUser('Old', '1234')).rejects.toMatchObject({
      statusCode: 401,
      message: 'Account is inactive',
    });
  });

  it('stores a bcrypt hash, not the raw PIN', async () => {
    const created = seedUser({ name: 'HashMe' });
    const row = users.getById(created.id)!;
    expect(row.pin_hash).not.toBe('1234');
    expect(await bcrypt.compare('1234', row.pin_hash)).toBe(true);
  });
});

describe('login / user PIN schemas', () => {
  it('loginBody enforces pinMin–pinMax', () => {
    expect(loginBody.safeParse({ name: 'A', pin: '1'.repeat(Limits.pinMin) }).success).toBe(true);
    expect(loginBody.safeParse({ name: 'A', pin: '1'.repeat(Limits.pinMax) }).success).toBe(true);
    expect(loginBody.safeParse({ name: 'A', pin: '1'.repeat(Limits.pinMin - 1) }).success).toBe(
      false,
    );
    expect(loginBody.safeParse({ name: 'A', pin: '1'.repeat(Limits.pinMax + 1) }).success).toBe(
      false,
    );
    expect(loginBody.safeParse({ name: '', pin: '1234' }).success).toBe(false);
  });

  it('userCreateBody accepts PIN at bounds and rejects out of range', () => {
    expect(userCreateBody.safeParse({ name: 'A', pin: '1'.repeat(Limits.pinMin) }).success).toBe(
      true,
    );
    expect(userCreateBody.safeParse({ name: 'A', pin: '1'.repeat(Limits.pinMax) }).success).toBe(
      true,
    );
    expect(
      userCreateBody.safeParse({ name: 'A', pin: '1'.repeat(Limits.pinMin - 1) }).success,
    ).toBe(false);
    expect(
      userCreateBody.safeParse({ name: 'A', pin: '1'.repeat(Limits.pinMax + 1) }).success,
    ).toBe(false);
  });

  it('userPatchBody allows optional PIN within bounds', () => {
    expect(userPatchBody.safeParse({ pin: '12345' }).success).toBe(true);
    expect(userPatchBody.safeParse({ pin: '12' }).success).toBe(false);
    expect(userPatchBody.safeParse({ active: false }).success).toBe(true);
  });
});

describe('user PIN lifecycle', () => {
  beforeEach(() => {
    resetTransactionalData();
  });

  it('updates PIN and allows login with the new one only', async () => {
    const created = seedUser({ name: 'Reset' });
    users.update(created.id, { pin: '567890' });
    await expect(authenticateUser('Reset', '1234')).rejects.toBeInstanceOf(HttpError);
    const ok = await authenticateUser('Reset', '567890');
    expect(ok.user_id).toBe(created.id);
  });

  it('detects duplicate names the same way create-user route does', () => {
    seedUser({ name: 'Dup' });
    expect(users.getByName('dup')).toBeTruthy();
    expect(users.getByName('DUP')).toBeTruthy();
  });
});

describe('auth middleware', () => {
  beforeEach(() => {
    resetTransactionalData();
  });

  function fakeRequest(headers: Record<string, string>): FastifyRequest {
    return { headers, auth: undefined } as unknown as FastifyRequest;
  }

  it('attachAuth populates request.auth for active users', async () => {
    const admin = seedUser({ name: 'Boss', role: 'admin' });
    const req = fakeRequest({ 'x-user-id': admin.id, 'x-user-role': 'admin' });
    await attachAuth(req);
    expect(req.auth).toEqual({ userId: admin.id, role: 'admin', name: 'Boss' });
    expect(requireAuth(req).role).toBe('admin');
    expect(requireAdmin(req).userId).toBe(admin.id);
  });

  it('attachAuth ignores inactive or unknown users', async () => {
    const waiter = seedUser({ name: 'Gone', role: 'waiter' });
    users.update(waiter.id, { active: 0 });
    const inactiveReq = fakeRequest({ 'x-user-id': waiter.id, 'x-user-role': 'waiter' });
    await attachAuth(inactiveReq);
    expect(inactiveReq.auth).toBeUndefined();

    const missing = fakeRequest({ 'x-user-id': 'nope', 'x-user-role': 'admin' });
    await attachAuth(missing);
    expect(missing.auth).toBeUndefined();
  });

  it('requireAdmin rejects waiters', async () => {
    const waiter = seedUser({ name: 'Wait', role: 'waiter' });
    const req = fakeRequest({ 'x-user-id': waiter.id, 'x-user-role': 'waiter' });
    await attachAuth(req);
    expect(() => requireAdmin(req)).toThrowError(/admin only/i);
  });

  it('requireAuth throws when unauthenticated', () => {
    const req = fakeRequest({});
    expect(() => requireAuth(req)).toThrowError(/authentication required/i);
  });
});
