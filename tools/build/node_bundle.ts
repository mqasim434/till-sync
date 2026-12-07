import fs from 'node:fs';
import https from 'node:https';
import path from 'node:path';
import { BUNDLED_NODE_VERSION } from './constants';
import { ensureDir, repoRoot, rmrf, run } from './fs_utils';

function download(url: string, dest: string): Promise<void> {
  ensureDir(path.dirname(dest));
  return new Promise((resolve, reject) => {
    const file = fs.createWriteStream(dest);
    https
      .get(url, (res) => {
        if (res.statusCode && res.statusCode >= 300 && res.statusCode < 400 && res.headers.location) {
          file.close();
          fs.unlinkSync(dest);
          download(res.headers.location, dest).then(resolve, reject);
          return;
        }
        if (res.statusCode !== 200) {
          reject(new Error(`Download failed ${res.statusCode} for ${url}`));
          return;
        }
        res.pipe(file);
        file.on('finish', () => file.close(() => resolve()));
      })
      .on('error', (err) => {
        try {
          fs.unlinkSync(dest);
        } catch {
          // ignore
        }
        reject(err);
      });
  });
}

/** Download portable Node win-x64 and copy node.exe (+ dlls) into `destDir`. */
export async function ensureWindowsNodeBundle(destDir: string): Promise<void> {
  const cacheDir = path.join(repoRoot(), 'tools', 'build', '.cache');
  const zipName = `node-v${BUNDLED_NODE_VERSION}-win-x64.zip`;
  const zipPath = path.join(cacheDir, zipName);
  const extractDir = path.join(cacheDir, `node-v${BUNDLED_NODE_VERSION}-win-x64`);
  const url = `https://nodejs.org/dist/v${BUNDLED_NODE_VERSION}/${zipName}`;

  if (!fs.existsSync(zipPath)) {
    console.log(`Downloading portable Node ${BUNDLED_NODE_VERSION}…`);
    await download(url, zipPath);
  }

  if (!fs.existsSync(path.join(extractDir, 'node.exe'))) {
    rmrf(extractDir);
    ensureDir(cacheDir);
    if (process.platform === 'win32') {
      run(
        'powershell.exe',
        [
          '-NoProfile',
          '-Command',
          `Expand-Archive -Path '${zipPath.replace(/'/g, "''")}' -DestinationPath '${cacheDir.replace(/'/g, "''")}' -Force`,
        ],
      );
    } else {
      run('unzip', ['-o', zipPath, '-d', cacheDir]);
    }
  }

  rmrf(destDir);
  ensureDir(destDir);
  for (const name of ['node.exe', 'LICENSE', 'README.md']) {
    const src = path.join(extractDir, name);
    if (fs.existsSync(src)) {
      fs.copyFileSync(src, path.join(destDir, name));
    }
  }
  // Some Node builds ship extra DLLs beside node.exe.
  for (const entry of fs.readdirSync(extractDir)) {
    if (entry.toLowerCase().endsWith('.dll')) {
      fs.copyFileSync(path.join(extractDir, entry), path.join(destDir, entry));
    }
  }
  console.log(`Bundled Node → ${destDir}`);
}
