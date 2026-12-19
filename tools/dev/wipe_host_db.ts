#!/usr/bin/env npx tsx
/**
 * Wipe all rows from the host SQLite DB (keeps schema).
 *
 *   npx tsx tools/dev/wipe_host_db.ts
 */
import path from 'node:path';

process.env.TILLSYNC_DB_PATH =
  process.env.TILLSYNC_DB_PATH ??
  path.resolve(process.cwd(), 'server/data/tillsync.sqlite');
process.env.NODE_ENV = process.env.NODE_ENV ?? 'development';
process.env.TILLSYNC_DISABLE_PRINT = '1';

async function main(): Promise<void> {
  const { db } = await import('../../server/src/core/db/connection');

  db.pragma('foreign_keys = OFF');
  const tables = (
    db
      .prepare(
        `SELECT name FROM sqlite_master
         WHERE type = 'table'
           AND name NOT LIKE 'sqlite_%'
           AND name != 'schema_version'`,
      )
      .all() as Array<{ name: string }>
  ).map((r) => r.name);

  const tx = db.transaction(() => {
    for (const t of tables) {
      db.exec(`DELETE FROM "${t}"`);
      console.log(`cleared ${t}`);
    }
  });
  tx();
  db.pragma('foreign_keys = ON');
  try {
    db.exec('VACUUM');
  } catch (e) {
    console.warn('VACUUM skipped (DB may be open elsewhere):', e);
  }

  for (const t of tables) {
    const row = db.prepare(`SELECT COUNT(*) AS c FROM "${t}"`).get() as { c: number };
    console.log(`  ${t}: ${row.c}`);
  }
  console.log(`Wiped ${process.env.TILLSYNC_DB_PATH}`);
  console.log('Restart the host — Admin will be re-seeded on empty users if configured.');
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
