import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Talks to the "TillSync phone calls" Windows package (`apps/admin/call_helper`),
/// which holds the Bluetooth connection to the phone.
abstract class CallHelper {
  /// Starts the helper and streams its messages until it exits.
  ///
  /// Throws [CallHelperMissing] when the package is not installed.
  Future<Stream<Map<String, dynamic>>> start();

  void send(String cmd, {String? id});

  void stop();

  /// Files for installing the package, or null when this build has none.
  String? get installScript;

  Future<void> install();
}

class CallHelperMissing implements Exception {}

class WindowsCallHelper implements CallHelper {
  Process? _process;

  /// Windows puts the alias of an installed package here. It has to be started
  /// this way, because only then does the helper count as an installed app.
  static String? get _alias {
    final local = Platform.environment['LOCALAPPDATA'];
    return local == null
        ? null
        : p.join(local, 'Microsoft', 'WindowsApps', 'tillsync-calls.exe');
  }

  @override
  Future<Stream<Map<String, dynamic>>> start() async {
    final alias = _alias;
    if (!Platform.isWindows || alias == null) throw CallHelperMissing();
    final Process process;
    try {
      process = await Process.start(alias, const ['--tillsync']);
    } on ProcessException {
      throw CallHelperMissing();
    }
    _process = process;
    // Writing to a helper that has just exited must not surface as an app error.
    unawaited(process.stdin.done.catchError((Object _) {}));
    unawaited(process.stderr.drain<void>().catchError((Object _) {}));
    return process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .map(_decode)
        .where((m) => m != null)
        .cast<Map<String, dynamic>>();
  }

  static Map<String, dynamic>? _decode(String line) {
    try {
      final value = jsonDecode(line);
      return value is Map<String, dynamic> ? value : null;
    } on FormatException {
      return null;
    }
  }

  @override
  void send(String cmd, {String? id}) {
    try {
      _process?.stdin.writeln(jsonEncode({'cmd': cmd, if (id != null) 'id': id}));
    } catch (_) {
      // Already closed; the ended stream reports it.
    }
  }

  /// Closing stdin lets the helper release the phone and exit by itself.
  @override
  void stop() {
    final process = _process;
    _process = null;
    if (process != null) unawaited(process.stdin.close().catchError((Object _) {}));
  }

  @override
  String? get installScript {
    if (!Platform.isWindows) return null;
    final file = File(
      p.join(File(Platform.resolvedExecutable).parent.path, 'call-helper', 'install.ps1'),
    );
    return file.existsSync() ? file.path : null;
  }

  @override
  Future<void> install() async {
    final script = installScript;
    if (script == null) throw CallHelperMissing();
    final result = await Process.run('powershell.exe', [
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      script,
    ]);
    if (result.exitCode != 0) {
      final message = (result.stderr as String).trim();
      throw StateError(message.isEmpty ? 'Setup did not finish.' : message);
    }
  }
}
