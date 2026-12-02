#!/usr/bin/env npx tsx
import fs from 'node:fs';
import { verifyLicenseObject } from '../../server/src/core/license/verify';
import { getLicensePublicKeyPem } from '../../server/src/core/license/publicKey';

function argValue(flag: string): string | undefined {
  const i = process.argv.indexOf(flag);
  if (i === -1) return undefined;
  return process.argv[i + 1];
}

const inPath = argValue('--in') ?? process.argv[2];
const keyPath = argValue('--key');

if (!inPath) {
  console.error('Usage: npx tsx tools/license/verify.ts --in client.license.json [--key public.pem]');
  process.exit(1);
}

const raw = JSON.parse(fs.readFileSync(inPath, 'utf8')) as unknown;
const pem = keyPath ? fs.readFileSync(keyPath, 'utf8') : getLicensePublicKeyPem();
const result = verifyLicenseObject(raw, pem);
if (!result.ok) {
  console.error(`INVALID: ${result.error}`);
  process.exit(1);
}
console.log(`OK: ${result.license.license_id} (${result.license.business_name})`);
console.log(`modules: ${result.license.modules.join(', ')}`);
