import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { readAppVersion } from '../src/core/version';

describe('readAppVersion', () => {
  it('reads VERSION from process cwd when present', () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'tillsync-ver-'));
    fs.writeFileSync(path.join(dir, 'VERSION'), '9.8.7\n');
    const prev = process.cwd();
    try {
      process.chdir(dir);
      expect(readAppVersion()).toBe('9.8.7');
    } finally {
      process.chdir(prev);
    }
  });
});
