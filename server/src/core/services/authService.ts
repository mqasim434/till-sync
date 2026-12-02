import bcrypt from 'bcrypt';
import { users } from '../db/index';
import { HttpError } from '../middleware/errorHandler';
import type { UserRole } from '../../types';

export type AuthLoginResult = {
  user_id: string;
  name: string;
  role: UserRole;
  allowed_modules: string[] | null;
};

function parseAllowedModules(raw: string | null | undefined): string[] | null {
  if (raw == null || raw === '') return null;
  try {
    const parsed = JSON.parse(raw) as unknown;
    if (!Array.isArray(parsed)) return null;
    return parsed.filter((x): x is string => typeof x === 'string' && x.length > 0);
  } catch {
    return null;
  }
}

/**
 * Verify name + PIN against the host user table.
 * Same rules as POST /api/auth/login.
 */
export async function authenticateUser(name: string, pin: string): Promise<AuthLoginResult> {
  const user = users.getByName(name.trim());
  if (!user) {
    throw new HttpError(401, 'Invalid name or PIN');
  }
  if (!user.active) {
    throw new HttpError(401, 'Account is inactive');
  }
  const ok = await bcrypt.compare(pin, user.pin_hash);
  if (!ok) {
    throw new HttpError(401, 'Invalid name or PIN');
  }
  return {
    user_id: user.id,
    name: user.name,
    role: user.role,
    allowed_modules: parseAllowedModules(user.allowed_modules),
  };
}
