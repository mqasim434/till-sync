import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

export function repoRoot(): string {
  return path.resolve(__dirname, '../..');
}

export function ensureDir(dir: string): void {
  fs.mkdirSync(dir, { recursive: true });
}

export function rmrf(target: string): void {
  fs.rmSync(target, { recursive: true, force: true });
}

export function copyFile(src: string, dest: string): void {
  ensureDir(path.dirname(dest));
  fs.copyFileSync(src, dest);
}

/** Recursive copy; skips node_modules/.git/build by default. */
export function copyDir(
  src: string,
  dest: string,
  opts?: { skip?: RegExp },
): void {
  const skip = opts?.skip ?? /(?:^|[\\/])(node_modules|\.git|build|\.dart_tool)(?:[\\/]|$)/;
  ensureDir(dest);
  for (const entry of fs.readdirSync(src, { withFileTypes: true })) {
    const from = path.join(src, entry.name);
    const to = path.join(dest, entry.name);
    if (skip.test(from)) continue;
    if (entry.isDirectory()) copyDir(from, to, opts);
    else copyFile(from, to);
  }
}

export function readVersion(root = repoRoot(), override?: string): string {
  if (override?.trim()) return override.trim();
  const file = path.join(root, 'VERSION');
  const raw = fs.readFileSync(file, 'utf8').trim();
  const line = raw.split(/\r?\n/)[0]?.trim();
  if (!line) throw new Error('VERSION file is empty');
  return line;
}

/** Quote one argv so spaces survive when spawn runs through a shell. */
function quoteForShell(arg: string): string {
  if (process.platform === 'win32') {
    if (!/[\s"&|<>^()]/.test(arg)) return arg;
    return `"${arg.replace(/"/g, '""')}"`;
  }
  if (!/[^A-Za-z0-9_./:=+,@%-]/.test(arg)) return arg;
  return `'${arg.replace(/'/g, `'\\''`)}'`;
}

export function run(
  command: string,
  args: string[],
  opts: { cwd?: string; env?: NodeJS.ProcessEnv; shell?: boolean } = {},
): void {
  const useShell = opts.shell ?? false;
  const finalArgs = useShell ? args.map(quoteForShell) : args;
  console.log(`$ ${command} ${finalArgs.join(' ')}`);
  const result = spawnSync(command, finalArgs, {
    cwd: opts.cwd ?? repoRoot(),
    env: opts.env ?? process.env,
    stdio: 'inherit',
    shell: useShell,
  });
  if (result.status !== 0) {
    throw new Error(`${command} exited with ${result.status}`);
  }
}

/**
 * Node refuses to start .bat files without a shell, so Windows needs one;
 * `run` quotes the arguments, which keeps --dart-define values with spaces whole.
 */
export function runFlutter(args: string[], opts: { cwd?: string; env?: NodeJS.ProcessEnv } = {}): void {
  const windows = process.platform === 'win32';
  run(windows ? 'flutter.bat' : 'flutter', args, { ...opts, shell: windows });
}

export function zipDirectory(sourceDir: string, zipPath: string): void {
  ensureDir(path.dirname(zipPath));
  if (fs.existsSync(zipPath)) fs.unlinkSync(zipPath);
  if (process.platform === 'win32') {
    run(
      'powershell.exe',
      [
        '-NoProfile',
        '-Command',
        `Compress-Archive -Path '${sourceDir.replace(/'/g, "''")}\\*' -DestinationPath '${zipPath.replace(/'/g, "''")}' -Force`,
      ],
      { shell: false },
    );
    return;
  }
  run('zip', ['-r', zipPath, '.'], { cwd: sourceDir });
}
