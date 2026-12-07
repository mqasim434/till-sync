import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../device.dart';
import '../../domain/models/models.dart';

/// Plays a short chime when a remote (e.g. waiter phone) order arrives.
class OrderAlertPlayer {
  OrderAlertPlayer();

  final AudioPlayer _player = AudioPlayer();
  Uint8List? _chimeBytes;
  String? _tempWavPath;
  DateTime? _lastPlayedAt;
  String? _lastOrderId;

  static const _assetPath = 'assets/sounds/order_chime.wav';

  static bool get isDesktopAlertSupported =>
      !kIsWeb && !isWaiterDevice;

  Future<void> ensureReady() async {
    if (!isDesktopAlertSupported) return;
    try {
      await _loadChimeBytes();
      await _ensureTempWav();
      if (!Platform.isWindows) {
        await _player.setReleaseMode(ReleaseMode.stop);
        await _player.setPlayerMode(PlayerMode.mediaPlayer);
        await _player.setVolume(1.0);
      }
    } catch (e) {
      // ignore: avoid_print
      print('[TillSync] order alert audio init failed: $e');
    }
  }

  Future<void> _loadChimeBytes() async {
    if (_chimeBytes != null) return;
    final data = await rootBundle.load(_assetPath);
    _chimeBytes = data.buffer.asUint8List();
  }

  Future<String> _ensureTempWav() async {
    if (_tempWavPath != null && await File(_tempWavPath!).exists()) {
      return _tempWavPath!;
    }
    await _loadChimeBytes();
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, 'tillsync_order_chime.wav'));
    await file.writeAsBytes(_chimeBytes!, flush: true);
    _tempWavPath = file.path;
    return file.path;
  }

  /// Play when a live [order.created] event arrives from another device.
  Future<void> onRemoteOrderCreated({
    required Order order,
    required String? localUserId,
  }) async {
    if (!isDesktopAlertSupported) return;
    if (localUserId != null &&
        localUserId.isNotEmpty &&
        order.placedByUserId == localUserId) {
      return;
    }
    final now = DateTime.now();
    if (_lastOrderId == order.id &&
        _lastPlayedAt != null &&
        now.difference(_lastPlayedAt!) < const Duration(seconds: 4)) {
      return;
    }
    _lastOrderId = order.id;
    _lastPlayedAt = now;
    await _play();
  }

  /// Kitchen display: chime when a new ticket appears (any platform).
  Future<void> playTicketChime() async {
    await _play(force: true);
  }

  Future<void> _play({bool force = false}) async {
    if (!force && !isDesktopAlertSupported) return;

    if (!kIsWeb && Platform.isWindows) {
      final ok = await _playWindowsNative();
      if (ok) return;
      await _playWindowsBeeps();
      return;
    }

    await _playWithAudioplayers();
  }

  /// Windows: System.Media.SoundPlayer — reliable without audioplayers quirks.
  Future<bool> _playWindowsNative() async {
    try {
      final path = await _ensureTempWav();
      final escaped = path.replaceAll("'", "''");
      final result = await Process.run(
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-ExecutionPolicy',
          'Bypass',
          '-Command',
          "\$p = New-Object System.Media.SoundPlayer -ArgumentList '$escaped'; "
              '\$p.Load(); \$p.PlaySync();',
        ],
        runInShell: false,
      );
      if (result.exitCode == 0) {
        // ignore: avoid_print
        print('[TillSync] order alert: Windows SoundPlayer ok');
        return true;
      }
      // ignore: avoid_print
      print(
        '[TillSync] order alert: SoundPlayer exit ${result.exitCode} '
        'stderr=${result.stderr}',
      );
      return false;
    } catch (e) {
      // ignore: avoid_print
      print('[TillSync] order alert: SoundPlayer failed: $e');
      return false;
    }
  }

  /// Guaranteed audible on a Windows desktop session.
  Future<void> _playWindowsBeeps() async {
    try {
      await Process.run(
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          '[console]::beep(880,160); [console]::beep(1175,180); [console]::beep(1568,260)',
        ],
        runInShell: false,
      );
      // ignore: avoid_print
      print('[TillSync] order alert: console beep fallback');
    } catch (e) {
      // ignore: avoid_print
      print('[TillSync] order alert: beep failed: $e');
      try {
        await SystemSound.play(SystemSoundType.alert);
      } catch (_) {}
    }
  }

  Future<void> _playWithAudioplayers() async {
    try {
      await _loadChimeBytes();
      final bytes = _chimeBytes;
      if (bytes == null || bytes.isEmpty) {
        throw StateError('order chime asset empty');
      }
      try {
        await _player.stop();
      } catch (_) {}
      await _player.setReleaseMode(ReleaseMode.stop);
      await _player.setPlayerMode(PlayerMode.mediaPlayer);
      await _player.setVolume(1.0);
      await _player.play(BytesSource(bytes, mimeType: 'audio/wav'));
      // ignore: avoid_print
      print('[TillSync] order alert: audioplayers ok');
    } catch (e) {
      // ignore: avoid_print
      print('[TillSync] order alert: audioplayers failed: $e');
      try {
        await SystemSound.play(SystemSoundType.alert);
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    try {
      await _player.dispose();
    } catch (_) {}
  }
}
