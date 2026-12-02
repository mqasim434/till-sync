import { createPublicKey, verify } from 'node:crypto';
import { licensePayloadBytes } from './canonical';
import { getLicensePublicKeyPem } from './publicKey';
import { licenseBodySchema, type LicenseFile } from './schema';

export type VerifyResult =
  | { ok: true; license: LicenseFile }
  | { ok: false; error: string };

export function verifyLicenseObject(raw: unknown, publicKeyPem?: string): VerifyResult {
  const parsed = licenseBodySchema.safeParse(raw);
  if (!parsed.success) {
    return { ok: false, error: parsed.error.issues.map((i) => i.message).join('; ') };
  }
  const license = parsed.data;
  const payload = licensePayloadBytes(license as unknown as Record<string, unknown>);
  let signature: Buffer;
  try {
    signature = Buffer.from(license.signature, 'base64');
  } catch {
    return { ok: false, error: 'Invalid signature encoding' };
  }
  try {
    const key = createPublicKey(publicKeyPem ?? getLicensePublicKeyPem());
    const ok = verify(null, payload, key, signature);
    if (!ok) return { ok: false, error: 'Invalid license signature' };
    return { ok: true, license };
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    return { ok: false, error: `License verify failed: ${message}` };
  }
}
