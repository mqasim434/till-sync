import fs from 'node:fs';
import path from 'node:path';

/** Read the product version from a root or host `VERSION` file (fallback 1.0.0). */
export function readAppVersion(): string {
  const candidates = [
    path.resolve(process.cwd(), 'VERSION'),
    path.resolve(__dirname, '../../../VERSION'),
    path.resolve(__dirname, '../../../../VERSION'),
  ];
  for (const file of candidates) {
    try {
      if (!fs.existsSync(file)) continue;
      const raw = fs.readFileSync(file, 'utf8').trim();
      const line = raw.split(/\r?\n/)[0]?.trim() ?? '';
      if (line) return line;
    } catch {
      // try next
    }
  }
  return process.env.TILLSYNC_APP_VERSION?.trim() || '1.0.0';
}
