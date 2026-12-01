import fs from 'node:fs';
import path from 'node:path';
import { getDbPath } from '../db/index';

const INTERVAL_MS = 15 * 60 * 1000;
const KEEP = 48;
let lastSnapshotAt: string | null = null;
let lastSnapshotPath: string | null = null;

function backupDir(): string {
  return path.resolve(__dirname, '../../../backups');
}

export function snapshotDatabase(): string {
  const destDir = backupDir();
  if (!fs.existsSync(destDir)) {
    fs.mkdirSync(destDir, { recursive: true });
  }

  const stamp = new Date().toISOString().replace(/[:.]/g, '-');
  const dest = path.join(destDir, `tillsync-${stamp}.sqlite`);
  fs.copyFileSync(getDbPath(), dest);

  const wal = `${getDbPath()}-wal`;
  const shm = `${getDbPath()}-shm`;
  if (fs.existsSync(wal)) fs.copyFileSync(wal, `${dest}-wal`);
  if (fs.existsSync(shm)) fs.copyFileSync(shm, `${dest}-shm`);

  pruneOld(destDir);
  lastSnapshotAt = new Date().toISOString();
  lastSnapshotPath = dest;
  return dest;
}

function pruneOld(dir: string): void {
  const files = fs
    .readdirSync(dir)
    .filter((f) => f.endsWith('.sqlite'))
    .map((f) => ({ name: f, time: fs.statSync(path.join(dir, f)).mtimeMs }))
    .sort((a, b) => b.time - a.time);

  for (const extra of files.slice(KEEP)) {
    const base = path.join(dir, extra.name);
    for (const p of [base, `${base}-wal`, `${base}-shm`]) {
      if (fs.existsSync(p)) fs.unlinkSync(p);
    }
  }
}

export function getBackupStatus(): { last_snapshot_at: string | null; last_snapshot_path: string | null } {
  return { last_snapshot_at: lastSnapshotAt, last_snapshot_path: lastSnapshotPath };
}

export function startBackupService(): NodeJS.Timeout {
  try {
    snapshotDatabase();
  } catch (err) {
    console.error('[backup] initial snapshot failed', err);
  }
  const timer = setInterval(() => {
    try {
      snapshotDatabase();
    } catch (err) {
      console.error('[backup] snapshot failed', err);
    }
  }, INTERVAL_MS);
  timer.unref();
  return timer;
}
