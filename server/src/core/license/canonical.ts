/** Canonical JSON for Ed25519 license signatures — shared by server and tools/license. */

export function canonicalise(value: unknown): string {
  return JSON.stringify(sortKeys(value));
}

function sortKeys(value: unknown): unknown {
  if (value === null || typeof value !== 'object') return value;
  if (Array.isArray(value)) return value.map(sortKeys);
  const obj = value as Record<string, unknown>;
  const sorted: Record<string, unknown> = {};
  for (const key of Object.keys(obj).sort()) {
    sorted[key] = sortKeys(obj[key]);
  }
  return sorted;
}

/** Payload bytes that are signed / verified (license object without `signature`). */
export function licensePayloadBytes(license: Record<string, unknown>): Buffer {
  const { signature: _sig, ...rest } = license;
  return Buffer.from(canonicalise(rest), 'utf8');
}
