const fs = require('fs');
const path = require('path');

const src = path.join(__dirname, '..', 'src', 'core', 'db', 'schema.sql');
const destDir = path.join(__dirname, '..', 'dist', 'core', 'db');
const dest = path.join(destDir, 'schema.sql');

fs.mkdirSync(destDir, { recursive: true });
fs.copyFileSync(src, dest);

// Keep receipt logo available next to the host package.
const assetsDir = path.join(__dirname, '..', 'assets');
fs.mkdirSync(assetsDir, { recursive: true });
const logoCandidates = [
  path.join(__dirname, '..', '..', 'apps', 'admin', 'assets', 'logo.png'),
  path.join(__dirname, '..', '..', 'client', 'assets', 'logo.png'),
  path.join(assetsDir, 'logo.png'),
];
for (const candidate of logoCandidates) {
  if (fs.existsSync(candidate) && path.resolve(candidate) !== path.resolve(path.join(assetsDir, 'logo.png'))) {
    fs.copyFileSync(candidate, path.join(assetsDir, 'logo.png'));
    break;
  }
}
