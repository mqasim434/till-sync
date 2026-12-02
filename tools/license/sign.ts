#!/usr/bin/env npx tsx
import fs from 'node:fs';
import { createPrivateKey, sign } from 'node:crypto';
import { licensePayloadBytes } from './canonical';
import { licenseBodySchema } from '../../server/src/core/license/schema';

function argValue(flag: string): string | undefined {
  const i = process.argv.indexOf(flag);
  if (i === -1) return undefined;
  return process.argv[i + 1];
}

const inPath = argValue('--in');
const keyPath = argValue('--key');
const outPath = argValue('--out');

if (!inPath || !keyPath || !outPath) {
  console.error('Usage: npx tsx tools/license/sign.ts --in client.json --key <private.pem> --out client.license.json');
  process.exit(1);
}

const raw = JSON.parse(fs.readFileSync(inPath, 'utf8')) as Record<string, unknown>;
const { signature: _ignore, ...withoutSig } = raw;
const parsed = licenseBodySchema.omit({ signature: true }).safeParse(withoutSig);
if (!parsed.success) {
  console.error(parsed.error.issues.map((i) => `${i.path.join('.')}: ${i.message}`).join('\n'));
  process.exit(1);
}

const body = parsed.data;
const payload = licensePayloadBytes(body as unknown as Record<string, unknown>);
const key = createPrivateKey(fs.readFileSync(keyPath));
const signature = sign(null, payload, key).toString('base64');
const signed = { ...body, signature };
fs.writeFileSync(outPath, `${JSON.stringify(signed, null, 2)}\n`);
console.log(`Wrote signed license to ${outPath}`);
