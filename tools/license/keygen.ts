#!/usr/bin/env npx tsx
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { generateKeyPairSync } from 'node:crypto';

function argValue(flag: string): string | undefined {
  const i = process.argv.indexOf(flag);
  if (i === -1) return undefined;
  return process.argv[i + 1];
}

const outPath =
  argValue('--out') ??
  argValue('--key') ??
  path.join(os.homedir(), '.tillsync', 'license_private.pem');

const { privateKey, publicKey } = generateKeyPairSync('ed25519');
const privatePem = privateKey.export({ type: 'pkcs8', format: 'pem' }).toString();
const publicPem = publicKey.export({ type: 'spki', format: 'pem' }).toString();

fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, privatePem, { mode: 0o600 });

console.log(`Private key written to ${outPath}`);
console.log('Public key (paste into server/src/core/license/publicKey.ts):\n');
console.log(publicPem);
