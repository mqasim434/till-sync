import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:tillsync_core/tillsync_core.dart';

/// Starts and watches the local TillSync Node host on desktop (admin laptop).
///
/// Tablets never spawn the host — only the counter PC should.
class HostProcessService implements HostProcess {
  HostProcessService({this.port = 3000});

  @override
  final int port;
  Timer? _watchdog;
  bool _starting = false;
  @override
  String? lastError;
  @override
  String? lastServerDir;
  @override
  String? lastNodePath;

  @override
  String get localBaseUrl => 'http://127.0.0.1:$port';

  @override
  bool get isDesktopHostMachine =>
      !Platform.isAndroid && !Platform.isIOS && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  Future<bool> isHealthy() async {
    try {
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 1),
          receiveTimeout: const Duration(seconds: 1),
        ),
      );
      final res = await dio.get<dynamic>('$localBaseUrl/api/health');
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Minimum `/api/health.api_version` required by this client build.
  /// Keep in sync with server `API_VERSION` (hall display queue customer fields need 11+).
  static const requiredApiVersion = 11;

  /// Ensure a host is reachable on localhost. Starts one if needed.
  /// If an old host is healthy but missing APIs, it is restarted.
  @override
  Future<bool> ensureRunning() async {
    if (!isDesktopHostMachine) return false;
    if (await isHealthy()) {
      if (await isApiCurrent()) return true;
      _log('host is healthy but outdated (api_version < $requiredApiVersion) — restarting');
      await stopListeningOnPort();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      return start(force: true);
    }
    return start();
  }

  Future<bool> isApiCurrent() async {
    try {
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 1),
          receiveTimeout: const Duration(seconds: 1),
        ),
      );
      final res = await dio.get<Map<String, dynamic>>('$localBaseUrl/api/health');
      final data = res.data;
      if (data == null) return false;
      final version = (data['api_version'] as num?)?.toInt() ?? 0;
      return version >= requiredApiVersion;
    } catch (_) {
      return false;
    }
  }

  /// Stop whatever process is listening on [port] (stale TillSync host).
  Future<void> stopListeningOnPort() async {
    if (!Platform.isWindows) return;
    try {
      await Process.run(
        'powershell.exe',
        [
          '-NoProfile',
          '-Command',
          'Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue | '
              'ForEach-Object { Stop-Process -Id \$_.OwningProcess -Force -ErrorAction SilentlyContinue }',
        ],
        runInShell: false,
      );
      _log('stopped listener(s) on port $port');
    } catch (e) {
      _log('stopListeningOnPort failed: $e');
    }
  }

  Future<bool> start({bool force = false}) async {
    if (!isDesktopHostMachine || _starting) return await isHealthy();
    _starting = true;
    lastError = null;
    try {
      if (!force && await isHealthy()) {
        if (await isApiCurrent()) return true;
        await stopListeningOnPort();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      } else if (force) {
        await stopListeningOnPort();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }

      final serverDir = await _resolveServerDir();
      if (serverDir == null) {
        lastError =
            'Could not find server/ (expected next to the app or at repo root).';
        _log(lastError!);
        return false;
      }
      lastServerDir = serverDir.path;

      final distJs = File(p.join(serverDir.path, 'dist', 'index.js'));
      if (!await distJs.exists()) {
        lastError =
            'Server not built. Run: cd server && npm install && npm run build';
        _log(lastError!);
        return false;
      }

      final nodeExe = await _resolveNodeExecutable(serverDir: serverDir);
      if (nodeExe == null) {
        lastError =
            'Node.js not found. Packaged builds ship host/node/; for development install Node LTS.';
        _log(lastError!);
        return false;
      }
      lastNodePath = nodeExe;

      final env = Map<String, String>.from(Platform.environment);
      env['PORT'] = '$port';
      env['HOST'] = '0.0.0.0';
      env['NODE_ENV'] = env['NODE_ENV'] ?? 'production';

      _log('starting: node=$nodeExe js=${distJs.path} cwd=${serverDir.path}');

      if (Platform.isWindows) {
        await _spawnWindowsHidden(
          nodeExe: nodeExe,
          scriptPath: distJs.path,
          workingDirectory: serverDir.path,
          environment: env,
        );
      } else {
        await Process.start(
          nodeExe,
          [distJs.path],
          workingDirectory: serverDir.path,
          environment: env,
          mode: ProcessStartMode.detached,
          runInShell: false,
        );
      }

      for (var i = 0; i < 50; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (await isHealthy() && await isApiCurrent()) {
          _log('healthy + api_version>=$requiredApiVersion on $localBaseUrl');
          return true;
        }
      }
      if (await isHealthy()) {
        lastError =
            'Host is running but outdated (api_version < $requiredApiVersion). '
            'Rebuild server/dist and restart TillSync.';
      } else {
        lastError =
            'Host process did not become healthy. Check server/logs/host-launch.log';
      }
      _log(lastError!);
      return false;
    } catch (e, st) {
      lastError = e.toString();
      _log('start error: $e\n$st');
      return false;
    } finally {
      _starting = false;
    }
  }

  void startWatchdog({Duration interval = const Duration(seconds: 12)}) {
    if (!isDesktopHostMachine) return;
    _watchdog?.cancel();
    _watchdog = Timer.periodic(interval, (_) async {
      if (_starting) return;
      if (await isHealthy()) {
        if (await isApiCurrent()) return;
        _log('watchdog: outdated host API — restarting');
        await stopListeningOnPort();
        await Future<void>.delayed(const Duration(milliseconds: 400));
        await start(force: true);
        return;
      }
      await start();
    });
  }

  @override
  void stopWatchdog() {
    _watchdog?.cancel();
    _watchdog = null;
  }

  /// Hidden, reliable Windows launch via wscript (no console flash).
  Future<void> _spawnWindowsHidden({
    required String nodeExe,
    required String scriptPath,
    required String workingDirectory,
    required Map<String, String> environment,
  }) async {
    final logsDir = Directory(p.join(workingDirectory, 'logs'));
    await logsDir.create(recursive: true);
    final vbsPath = p.join(logsDir.path, '_launch_host.vbs');

    String q(String s) => s.replaceAll('"', '""');
    final nodeWin = nodeExe.replaceAll('/', r'\');
    final scriptWin = scriptPath.replaceAll('/', r'\');
    final cwdWin = workingDirectory.replaceAll('/', r'\');

    final port = environment['PORT'] ?? '3000';
    final host = environment['HOST'] ?? '0.0.0.0';
    final nodeEnv = environment['NODE_ENV'] ?? 'production';

    // Window style 0 = hidden. Child inherits env from this WScript process.
    final vbs = '''
Set sh = CreateObject("WScript.Shell")
sh.Environment("Process")("PORT") = "$port"
sh.Environment("Process")("HOST") = "$host"
sh.Environment("Process")("NODE_ENV") = "$nodeEnv"
sh.CurrentDirectory = "${q(cwdWin)}"
sh.Run """${q(nodeWin)}"" ""${q(scriptWin)}""", 0, False
''';

    await File(vbsPath).writeAsString(vbs, flush: true);
    _log('wrote launcher $vbsPath');

    final result = await Process.run(
      'wscript.exe',
      [vbsPath],
      workingDirectory: workingDirectory,
      runInShell: false,
    );
    if (result.exitCode != 0) {
      throw StateError(
        'wscript failed (${result.exitCode}): ${result.stderr}',
      );
    }
  }

  /// Prefer the portable Node shipped next to the host (`host/node/`), then PATH.
  Future<String?> _resolveNodeExecutable({Directory? serverDir}) async {
    final bundled = await _bundledNodeCandidates(serverDir: serverDir);
    for (final path in bundled) {
      if (await File(path).exists()) {
        _log('using bundled node: $path');
        return path;
      }
    }

    if (Platform.isWindows) {
      try {
        final result = await Process.run('where.exe', ['node'], runInShell: false);
        if (result.exitCode == 0) {
          final lines = (result.stdout as String)
              .split(RegExp(r'\r?\n'))
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty);
          for (final line in lines) {
            if (line.toLowerCase().endsWith('.exe') && await File(line).exists()) {
              return line;
            }
          }
        }
      } catch (_) {}
      const fallbacks = [
        r'C:\Program Files\nodejs\node.exe',
        r'C:\Program Files (x86)\nodejs\node.exe',
      ];
      for (final path in fallbacks) {
        if (await File(path).exists()) return path;
      }
      return null;
    }

    try {
      final result = await Process.run('which', ['node']);
      if (result.exitCode == 0) {
        final path = (result.stdout as String).trim().split('\n').first.trim();
        if (path.isNotEmpty && await File(path).exists()) return path;
      }
    } catch (_) {}
    return 'node';
  }

  Future<List<String>> _bundledNodeCandidates({Directory? serverDir}) async {
    final out = <String>[];
    final dirs = <String>[];
    if (serverDir != null) dirs.add(serverDir.path);
    try {
      dirs.add(File(Platform.resolvedExecutable).parent.path);
    } catch (_) {}
    dirs.add(Directory.current.path);

    for (final dir in dirs) {
      if (Platform.isWindows) {
        out.add(p.join(dir, 'node', 'node.exe'));
        out.add(p.join(dir, 'host', 'node', 'node.exe'));
      } else {
        out.add(p.join(dir, 'node', 'bin', 'node'));
        out.add(p.join(dir, 'host', 'node', 'bin', 'node'));
      }
    }
    return out;
  }

  Future<Directory?> _resolveServerDir() async {
    final seen = <String>{};
    final seeds = <String>[
      Directory.current.path,
      File(Platform.resolvedExecutable).parent.path,
    ];

    try {
      seeds.add(File.fromUri(Platform.script).parent.path);
    } catch (_) {}

    for (final seed in seeds) {
      var dir = Directory(p.normalize(seed));
      for (var i = 0; i < 8; i++) {
        for (final name in ['server', 'host', 'tillsync-host']) {
          final candidate = Directory(p.join(dir.path, name));
          final key = p.normalize(candidate.path).toLowerCase();
          if (!seen.add(key)) continue;
          if (await _isServerDir(candidate)) return candidate;
        }
        final parent = dir.parent;
        if (parent.path == dir.path) break;
        dir = parent;
      }
    }
    return null;
  }

  Future<bool> _isServerDir(Directory dir) async {
    if (!await dir.exists()) return false;
    final hasDist = await File(p.join(dir.path, 'dist', 'index.js')).exists();
    final hasPkg = await File(p.join(dir.path, 'package.json')).exists();
    return hasDist || hasPkg;
  }

  Future<void> _log(String message) async {
    // ignore: avoid_print
    print('[TillSync] Host: $message');
    try {
      final dir = lastServerDir;
      if (dir == null) return;
      final logFile = File(p.join(dir, 'logs', 'host-launch.log'));
      await logFile.parent.create(recursive: true);
      await logFile.writeAsString(
        '${DateTime.now().toIso8601String()} $message\n',
        mode: FileMode.append,
      );
    } catch (_) {}
  }
}