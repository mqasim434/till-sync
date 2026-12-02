import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import '../../device.dart';
import '../../domain/models/models.dart';

/// Plays a short chime on desktop when a remote (e.g. waiter phone) order arrives.
class OrderAlertPlayer {
  OrderAlertPlayer();

  final AudioPlayer _player = AudioPlayer();
  bool _ready = false;
  DateTime? _lastPlayedAt;
  String? _lastOrderId;

  static bool get isDesktopAlertSupported =>
      !kIsWeb && !isWaiterDevice;

  Future<void> ensureReady() async {
    if (!isDesktopAlertSupported || _ready) return;
    try {
      await _player.setReleaseMode(ReleaseMode.stop);
      await _player.setPlayerMode(PlayerMode.lowLatency);
      _ready = true;
    } catch (e) {
      // ignore: avoid_print
      print('[TillSync] order alert audio init failed: $e');
    }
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
    // Debounce duplicate WS echoes / rapid reconnect replays.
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
    try {
      await _player.setReleaseMode(ReleaseMode.stop);
      await _player.setPlayerMode(PlayerMode.lowLatency);
      await _player.stop();
      await _player.play(AssetSource('sounds/order_chime.wav'), volume: 1.0);
    } catch (e) {
      // ignore: avoid_print
      print('[TillSync] kitchen ticket chime failed: $e');
    }
  }

  Future<void> _play() async {
    await ensureReady();
    if (!_ready) return;
    try {
      await _player.stop();
      await _player.play(AssetSource('sounds/order_chime.wav'), volume: 1.0);
    } catch (e) {
      // ignore: avoid_print
      print('[TillSync] order alert play failed: $e');
    }
  }

  Future<void> dispose() async {
    try {
      await _player.dispose();
    } catch (_) {}
  }
}
