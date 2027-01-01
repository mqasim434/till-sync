import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:tillsync_core/tillsync_core.dart';
import 'package:window_manager/window_manager.dart';

/// Gets the admin's attention while a call rings.
abstract class CallAttention {
  void startRinging();
  void stopRinging();
}

class DesktopCallAttention implements CallAttention {
  static const _pause = Duration(seconds: 1);

  final _player = OrderAlertPlayer();
  bool _ringing = false;

  /// Ends an old loop when a second call rings during its pause.
  int _round = 0;

  @override
  void startRinging() {
    if (_ringing) return;
    _ringing = true;
    unawaited(_ringLoop(++_round));
    unawaited(_raiseWindow(true));
  }

  @override
  void stopRinging() {
    if (!_ringing) return;
    _ringing = false;
    unawaited(_raiseWindow(false));
  }

  Future<void> _ringLoop(int round) async {
    while (_ringing && round == _round) {
      await _player.playTicketChime();
      await Future<void>.delayed(_pause);
    }
  }

  /// Windows may refuse to give focus to a background app, but staying on top
  /// still puts the popup in front of whatever is open.
  Future<void> _raiseWindow(bool onTop) async {
    if (kIsWeb || !Platform.isWindows) return;
    try {
      if (onTop) {
        if (await windowManager.isMinimized()) await windowManager.restore();
        await windowManager.show();
        await windowManager.focus();
      }
      await windowManager.setAlwaysOnTop(onTop);
    } catch (e) {
      debugPrint('[TillSync] could not raise the window: $e');
    }
  }
}
