import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

/** Isolate tests from the real host database. Must run before `db` is imported. */
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'tillsync-test-'));
process.env.TILLSYNC_DB_PATH = path.join(dir, 'test.sqlite');
process.env.TILLSYNC_DISABLE_PRINT = '1';
