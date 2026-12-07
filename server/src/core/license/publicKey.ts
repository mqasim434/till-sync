/**
 * Ed25519 public key used to verify client license files.
 * Generate a matching private key with: npx tsx tools/license/keygen.ts
 * Never commit the private key.
 */
export const LICENSE_PUBLIC_KEY_PEM = `-----BEGIN PUBLIC KEY-----
MCowBQYDK2VwAyEAo5I06AD+8KrgcErSqh6IEDB+l8DdWVq6dHV1GCnWV0Y=
-----END PUBLIC KEY-----
`;

/** Test-only override (vitest). Production always uses [LICENSE_PUBLIC_KEY_PEM]. */
let overridePem: string | null = null;

export function getLicensePublicKeyPem(): string {
  return overridePem ?? LICENSE_PUBLIC_KEY_PEM;
}

export function setLicensePublicKeyPemForTests(pem: string | null): void {
  overridePem = pem;
}
