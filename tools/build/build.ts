#!/usr/bin/env npx tsx
/**
 * Phase 8 client packaging.
 *
 * Usage:
 *   npx tsx tools/build/build.ts --license path/to/client.license.json
 *   npx tsx tools/build/build.ts --generic [--version 1.0.0]
 *   npx tsx tools/build/build.ts --license … --brand-name "Demo" --brand-icon icon.png
 *   npx tsx tools/build/build.ts --generic --skip-windows --skip-android  # smoke / CI partial
 */
import fs from 'node:fs';
import path from 'node:path';
import { verifyLicenseObject } from '../../server/src/core/license/verify';
import type { LicenseFile } from '../../server/src/core/license/schema';
import { ANDROID_APPS, BUNDLED_NODE_VERSION, WINDOWS_APPS } from './constants';
import {
  copyDir,
  copyFile,
  ensureDir,
  readVersion,
  repoRoot,
  rmrf,
  run,
  runFlutter,
  zipDirectory,
} from './fs_utils';
import { ensureWindowsNodeBundle } from './node_bundle';

type Args = {
  licensePath?: string;
  generic: boolean;
  out?: string;
  version?: string;
  brandName?: string;
  brandIcon?: string;
  skipWindows: boolean;
  skipAndroid: boolean;
  skipHostBundle: boolean;
  skipCallHelper: boolean;
};

function parseArgs(argv: string[]): Args {
  const args: Args = {
    generic: false,
    skipWindows: false,
    skipAndroid: false,
    skipHostBundle: false,
    skipCallHelper: false,
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const next = () => argv[++i];
    switch (a) {
      case '--license':
        args.licensePath = next();
        break;
      case '--generic':
        args.generic = true;
        break;
      case '--out':
        args.out = next();
        break;
      case '--version':
        args.version = next();
        break;
      case '--brand-name':
        args.brandName = next();
        break;
      case '--brand-icon':
        args.brandIcon = next();
        break;
      case '--skip-windows':
        args.skipWindows = true;
        break;
      case '--skip-android':
        args.skipAndroid = true;
        break;
      case '--skip-host-bundle':
        args.skipHostBundle = true;
        break;
      case '--skip-call-helper':
        args.skipCallHelper = true;
        break;
      case '--help':
      case '-h':
        printHelp();
        process.exit(0);
        break;
      default:
        if (a.startsWith('-')) throw new Error(`Unknown flag: ${a}`);
    }
  }
  return args;
}

function printHelp(): void {
  console.log(`TillSync client build

  --license <file.license.json>   Signed license (selects Android apps)
  --generic                       Build every app; no license pre-installed
  --out <dir>                     Output root (default dist/<client_id|generic>)
  --version x.y.z                 Override VERSION file
  --brand-name <name>             Counter window + Android labels
  --brand-icon <png>              Android launcher icon (copied to mipmaps)
  --skip-windows / --skip-android Partial builds for CI matrix
  --skip-call-helper              Counter without phone calls (no .NET 10 SDK needed)
`);
}

function dartDefines(version: string, brandName: string): string[] {
  return [
    `--dart-define=TILLSYNC_APP_VERSION=${version}`,
    `--dart-define=TILLSYNC_BRAND_NAME=${brandName}`,
  ];
}

function writeAndroidBrand(appDir: string, brandName: string, suffix: string, icon?: string): void {
  const stringsPath = path.join(appDir, 'android/app/src/main/res/values/strings.xml');
  const label = `${brandName} ${suffix}`.trim();
  fs.writeFileSync(
    stringsPath,
    `<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <string name="app_name">${escapeXml(label)}</string>\n</resources>\n`,
  );
  if (!icon) return;
  if (!fs.existsSync(icon)) throw new Error(`Brand icon not found: ${icon}`);
  const densities = ['mipmap-mdpi', 'mipmap-hdpi', 'mipmap-xhdpi', 'mipmap-xxhdpi', 'mipmap-xxxhdpi'];
  for (const d of densities) {
    const dest = path.join(appDir, 'android/app/src/main/res', d, 'ic_launcher.png');
    ensureDir(path.dirname(dest));
    fs.copyFileSync(icon, dest);
  }
}

function escapeXml(s: string): string {
  return s
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function patchWindowsTitle(brandName: string): () => void {
  const mainCpp = path.join(repoRoot(), 'apps/admin/windows/runner/main.cpp');
  const original = fs.readFileSync(mainCpp, 'utf8');
  const patched = original.replace(
    /window\.Create\(L"[^"]*",/,
    `window.Create(L"${brandName.replace(/\\/g, '\\\\').replace(/"/g, '\\"')}",`,
  );
  if (patched !== original) fs.writeFileSync(mainCpp, patched);
  return () => fs.writeFileSync(mainCpp, original);
}

async function prepareHostBundle(hostOut: string, version: string, license?: LicenseFile, licenseRaw?: string): Promise<void> {
  const root = repoRoot();
  const serverDir = path.join(root, 'server');
  rmrf(hostOut);
  ensureDir(hostOut);

  console.log('Building server dist…');
  run('npm', ['run', 'build'], { cwd: serverDir, shell: process.platform === 'win32' });

  copyDir(path.join(serverDir, 'dist'), path.join(hostOut, 'dist'));
  copyFile(path.join(serverDir, 'package.json'), path.join(hostOut, 'package.json'));
  const lock = path.join(serverDir, 'package-lock.json');
  if (fs.existsSync(lock)) copyFile(lock, path.join(hostOut, 'package-lock.json'));
  copyFile(path.join(root, 'VERSION'), path.join(hostOut, 'VERSION'));
  fs.writeFileSync(path.join(hostOut, 'VERSION'), `${version}\n`);

  console.log('Installing production node_modules for host…');
  const hasLock = fs.existsSync(path.join(hostOut, 'package-lock.json'));
  run('npm', hasLock ? ['ci', '--omit=dev'] : ['install', '--omit=dev'], {
    cwd: hostOut,
    shell: process.platform === 'win32',
  });

  const nodeDir = path.join(hostOut, 'node');
  await ensureWindowsNodeBundle(nodeDir);
  fs.writeFileSync(
    path.join(hostOut, 'node', 'VERSION.txt'),
    `Bundled Node ${BUNDLED_NODE_VERSION}\n`,
  );

  const dataDir = path.join(hostOut, 'data');
  ensureDir(dataDir);
  if (license && licenseRaw) {
    fs.writeFileSync(path.join(dataDir, 'license.json'), licenseRaw);
  }

  // Keep packaged host quiet by default.
  fs.writeFileSync(
    path.join(hostOut, '.env.example'),
    'PORT=3000\nHOST=0.0.0.0\nNODE_ENV=production\n',
  );
}

function writeReadme(outDir: string, opts: {
  clientId: string;
  version: string;
  brandName: string;
  built: string[];
  licensed: boolean;
}): void {
  const lines = [
    `${opts.brandName} install pack`,
    `Version: ${opts.version}`,
    `Client: ${opts.clientId}`,
    '',
    'Contents',
    '--------',
    ...opts.built.map((b) => `- ${b}`),
    '',
    'Counter (Windows)',
    '-----------------',
    '1. Unzip counter-windows.zip on the till PC.',
    '2. Run the TillSync (or branded) executable.',
    '3. The bundled host starts automatically from the host/ folder (no system Node needed).',
    opts.licensed
      ? '4. License is pre-installed under host/data/license.json.'
      : '4. Import a signed license from Settings → License and modules.',
    '5. Optional: answer phone calls on this PC from Customers → Phone setup.',
    '',
    'Waiter tablet (Android)',
    '-----------------------',
    '1. Install the waiter APK.',
    '2. Connect to the same Wi‑Fi as the counter.',
    '3. Scan the pairing QR from Settings → Network, then sign in with a PIN.',
    '',
    'Kitchen (Android or Windows)',
    '----------------------------',
    '1. Install the kitchen APK, or unzip kitchen-windows.zip and run the exe.',
    '2. Same LAN as the counter; pair via QR / IP, then kitchen PIN.',
    '',
    'Hall display (Android TV or Windows)',
    '------------------------------------',
    '1. Sideload the hall_display APK, or unzip hall_display-windows.zip and run the exe.',
    '2. Pair the host, then enter the 6-digit code from Settings → Devices → Pair hall display.',
    '',
  ];
  fs.writeFileSync(path.join(outDir, 'README.txt'), `${lines.join('\n')}\n`);
}

async function main(): Promise<void> {
  const args = parseArgs(process.argv.slice(2));
  if (!args.generic && !args.licensePath) {
    printHelp();
    throw new Error('Provide --license <file> or --generic');
  }
  if (args.generic && args.licensePath) {
    throw new Error('Use either --license or --generic, not both');
  }

  const root = repoRoot();
  const version = readVersion(root, args.version);
  let license: LicenseFile | undefined;
  let licenseRaw: string | undefined;
  let clientId = 'generic';
  let modules = new Set(ANDROID_APPS.map((a) => a.module));

  if (args.licensePath) {
    licenseRaw = fs.readFileSync(args.licensePath, 'utf8');
    const raw = JSON.parse(licenseRaw) as unknown;
    const verified = verifyLicenseObject(raw);
    if (!verified.ok) throw new Error(`License invalid: ${verified.error}`);
    license = verified.license;
    clientId = license.client_id;
    modules = new Set(license.modules);
    console.log(`License OK: ${license.license_id} (${license.business_name})`);
    console.log(`Modules: ${license.modules.join(', ')}`);
  } else {
    console.log('Generic build — all apps, no pre-installed license');
  }

  const brandName =
    args.brandName?.trim() ||
    license?.branding?.name?.trim() ||
    'TillSync';

  const outDir = path.resolve(
    args.out ?? path.join(root, 'dist', clientId),
  );
  ensureDir(outDir);
  const built: string[] = [];

  // --- Windows counter ---
  if (!args.skipWindows) {
    if (process.platform !== 'win32' && !args.skipHostBundle) {
      console.warn('Windows counter packaging is intended to run on Windows. Continuing host staging only if possible.');
    }
    const restoreTitle = patchWindowsTitle(brandName);
    try {
      if (!args.skipHostBundle && process.platform === 'win32') {
        const hostStaging = path.join(outDir, '_host_staging');
        await prepareHostBundle(hostStaging, version, license, licenseRaw);

        console.log('Building apps/admin (Windows)…');
        runFlutter(
          ['build', 'windows', '--release', ...dartDefines(version, brandName)],
          { cwd: path.join(root, 'apps/admin') },
        );

        const releaseDir = path.join(
          root,
          'apps/admin/build/windows/x64/runner/Release',
        );
        if (!fs.existsSync(releaseDir)) {
          throw new Error(`Windows release folder missing: ${releaseDir}`);
        }
        const counterOut = path.join(outDir, 'counter');
        rmrf(counterOut);
        copyDir(releaseDir, counterOut, { skip: /$^/ }); // copy everything from Release
        copyDir(hostStaging, path.join(counterOut, 'host'));
        if (!args.skipCallHelper) {
          console.log('Building phone call helper…');
          run('powershell.exe', [
            '-NoProfile',
            '-ExecutionPolicy',
            'Bypass',
            '-File',
            path.join(root, 'apps/admin/call_helper/build.ps1'),
            '-Out',
            path.join(counterOut, 'call-helper'),
            '-Version',
            version,
          ]);
        }

        const zipPath = path.join(outDir, 'counter-windows.zip');
        zipDirectory(counterOut, zipPath);
        built.push('counter-windows.zip (counter PC + bundled host)');
        rmrf(hostStaging);
      } else if (!args.skipHostBundle) {
        // Non-Windows: still prepare host staging for artifact upload from Windows job.
        const hostStaging = path.join(outDir, 'host-staging');
        console.log('Skipping flutter windows build on this OS; preparing host-staging only.');
        // Node bundle is Windows-only; skip here.
        const serverDir = path.join(root, 'server');
        run('npm', ['run', 'build'], { cwd: serverDir, shell: process.platform === 'win32' });
        rmrf(hostStaging);
        ensureDir(hostStaging);
        copyDir(path.join(serverDir, 'dist'), path.join(hostStaging, 'dist'));
        copyFile(path.join(serverDir, 'package.json'), path.join(hostStaging, 'package.json'));
        const lock = path.join(serverDir, 'package-lock.json');
        if (fs.existsSync(lock)) copyFile(lock, path.join(hostStaging, 'package-lock.json'));
        fs.writeFileSync(path.join(hostStaging, 'VERSION'), `${version}\n`);
        if (license && licenseRaw) {
          ensureDir(path.join(hostStaging, 'data'));
          fs.writeFileSync(path.join(hostStaging, 'data', 'license.json'), licenseRaw);
        }
        built.push('host-staging/ (Linux CI helper — finish on Windows runner)');
      }
    } finally {
      restoreTitle();
    }

    // Kitchen + hall display Windows (pair to counter host; no Node bundle).
    if (process.platform === 'win32') {
      for (const app of WINDOWS_APPS) {
        if (!args.generic && !modules.has(app.module)) {
          console.log(`Skipping ${app.id} Windows (module not in license)`);
          continue;
        }
        const appDir = path.join(root, app.dir);
        console.log(`Building ${app.id} (Windows)…`);
        runFlutter(
          ['build', 'windows', '--release', ...dartDefines(version, brandName)],
          { cwd: appDir },
        );
        const releaseDir = path.join(
          appDir,
          'build/windows/x64/runner/Release',
        );
        if (!fs.existsSync(releaseDir)) {
          throw new Error(`Windows release folder missing: ${releaseDir}`);
        }
        const appOut = path.join(outDir, `${app.id}-windows`);
        rmrf(appOut);
        copyDir(releaseDir, appOut, { skip: /$^/ });
        const zipPath = path.join(outDir, `${app.id}-windows.zip`);
        zipDirectory(appOut, zipPath);
        built.push(`${app.id}-windows.zip`);
      }
    }
  }

  // --- Android APKs ---
  if (!args.skipAndroid) {
    for (const app of ANDROID_APPS) {
      if (!args.generic && !modules.has(app.module)) {
        console.log(`Skipping ${app.id} (module not in license)`);
        continue;
      }
      const appDir = path.join(root, app.dir);
      const stringsPath = path.join(appDir, 'android/app/src/main/res/values/strings.xml');
      const stringsBackup = fs.existsSync(stringsPath)
        ? fs.readFileSync(stringsPath, 'utf8')
        : null;
      try {
        writeAndroidBrand(appDir, brandName, app.label, args.brandIcon);
        console.log(`Building ${app.id} APK…`);
        runFlutter(
          ['build', 'apk', '--release', ...dartDefines(version, brandName)],
          { cwd: appDir },
        );
        const apkSrc = path.join(appDir, 'build/app/outputs/flutter-apk/app-release.apk');
        if (!fs.existsSync(apkSrc)) throw new Error(`APK missing: ${apkSrc}`);
        const apkDir = path.join(outDir, app.id);
        ensureDir(apkDir);
        const apkName = `${app.id}-${version}.apk`;
        copyFile(apkSrc, path.join(apkDir, apkName));
        zipDirectory(apkDir, path.join(outDir, `${app.id}-android.zip`));
        built.push(`${apkName}`);
      } finally {
        if (stringsBackup != null) fs.writeFileSync(stringsPath, stringsBackup);
      }
    }
  }

  writeReadme(outDir, {
    clientId,
    version,
    brandName,
    built,
    licensed: Boolean(license),
  });

  console.log('');
  console.log(`Done → ${outDir}`);
  for (const b of built) console.log(`  • ${b}`);
}

main().catch((err) => {
  console.error(err instanceof Error ? err.message : err);
  process.exit(1);
});
