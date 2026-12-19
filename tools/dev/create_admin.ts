#!/usr/bin/env npx tsx
/**
 * Create the bootstrap Admin user if the users table is empty.
 *
 *   npx tsx tools/dev/create_admin.ts
 */
import path from 'node:path';

process.env.TILLSYNC_DB_PATH =
  process.env.TILLSYNC_DB_PATH ??
  path.resolve(process.cwd(), 'server/data/tillsync.sqlite');
process.env.NODE_ENV = process.env.NODE_ENV ?? 'development';

async function main(): Promise<void> {
  const { seedAdminIfEmpty, users } = await import('../../server/src/core/db/index.ts');
  const pin = seedAdminIfEmpty();
  if (pin) {
    console.log(`Created Admin account. Sign in as "Admin" with PIN ${pin}`);
  } else {
    console.log('Users already exist — bootstrap Admin was not created.');
  }
  for (const u of users.list()) {
    console.log(`  - ${u.name} (${u.role}) active=${u.active}`);
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
