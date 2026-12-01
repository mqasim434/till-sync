import fs from 'node:fs';
import path from 'node:path';
import Database from 'better-sqlite3';

/** Override with TILLSYNC_DB_PATH for tests (temp file). Default: server/data/tillsync.sqlite */
const configuredDbPath = process.env.TILLSYNC_DB_PATH?.trim();
const dataDir = configuredDbPath
  ? path.dirname(path.resolve(configuredDbPath))
  : path.resolve(__dirname, '../../../data');
const dbPath = configuredDbPath
  ? path.resolve(configuredDbPath)
  : path.join(dataDir, 'tillsync.sqlite');

if (!fs.existsSync(dataDir)) {
  fs.mkdirSync(dataDir, { recursive: true });
}

export const db = new Database(dbPath);
db.pragma('journal_mode = WAL');
db.pragma('foreign_keys = ON');
db.pragma('busy_timeout = 5000');

export function getDbPath(): string {
  return dbPath;
}

export function columnExists(table: string, column: string): boolean {
  const cols = db.prepare(`PRAGMA table_info(${table})`).all() as Array<{ name: string }>;
  return cols.some((c) => c.name === column);
}

export function hasForeignKey(table: string, column: string): boolean {
  const rows = db.prepare(`PRAGMA foreign_key_list(${table})`).all() as Array<{ from: string }>;
  return rows.some((row) => row.from === column);
}

export function getExisting<T>(table: string, id: string): T | undefined {
  return db.prepare(`SELECT * FROM ${table} WHERE id = ?`).get(id) as T | undefined;
}

export function withTransaction<T>(fn: () => T): T {
  const run = db.transaction(fn);
  return run();
}
