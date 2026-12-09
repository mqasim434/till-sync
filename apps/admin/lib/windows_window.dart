import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

const Size _kDefaultRestoreSize = Size(1600, 900);

Size? _savedRestoreSize;
Offset? _savedRestoreOrigin;

/// Borderless fullscreen covering the whole monitor (including over the
/// Windows taskbar) — same feel as a game / kiosk window.
Future<void> maximizeAdminWindow() async {
  if (!await windowManager.isFullScreen()) {
    final bounds = await windowManager.getBounds();
    // Remember a normal windowed rect so restore is never stuck full-bleed.
    if (bounds.width <= 1800 && bounds.height <= 1000) {
      _savedRestoreSize = bounds.size;
      _savedRestoreOrigin = bounds.topLeft;
    }
  }
  if (await windowManager.isMaximized()) {
    await windowManager.unmaximize();
  }
  await windowManager.setFullScreen(true);
}

/// Leave fullscreen and restore a normal desktop window with the custom menu
/// bar fully on-screen.
///
/// `window_manager`'s fullscreen exit can leave the HWND frameless + zoomed,
/// which clips [TillMenuBar] under the top of the monitor. We clear that state
/// and pin an explicit work-area rect.
Future<void> restoreAdminWindow() async {
  if (await windowManager.isFullScreen()) {
    await windowManager.setFullScreen(false);
  }
  if (await windowManager.isMaximized()) {
    await windowManager.unmaximize();
  }

  // setFullScreen(true) calls SetAsFrameless(); re-asserting the title-bar
  // style clears is_frameless_ and triggers a non-client recalc.
  await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
  await windowManager.setResizable(true);

  final display = await screenRetriever.getPrimaryDisplay();
  final workOrigin = display.visiblePosition ?? Offset.zero;
  final workSize = display.visibleSize ?? display.size;

  final wanted = _savedRestoreSize ?? _kDefaultRestoreSize;
  final width = math
      .min(wanted.width, math.max(workSize.width - 24, 800.0))
      .toDouble();
  final height = math
      .min(wanted.height, math.max(workSize.height - 24, 600.0))
      .toDouble();

  var left =
      _savedRestoreOrigin?.dx ?? (workOrigin.dx + (workSize.width - width) / 2);
  var top =
      _savedRestoreOrigin?.dy ??
      (workOrigin.dy + (workSize.height - height) / 2);

  final maxLeft = workOrigin.dx + math.max(workSize.width - width, 0.0);
  final maxTop = workOrigin.dy + math.max(workSize.height - height, 0.0);
  left = left.clamp(workOrigin.dx, maxLeft).toDouble();
  // Keep the custom menu bar fully below the top of the work area.
  top = top.clamp(workOrigin.dy, maxTop).toDouble();

  await windowManager.setBounds(Rect.fromLTWH(left, top, width, height));

  // Known Windows refresh: nudge size so DWM reapplies the frame after
  // leaving borderless fullscreen (window_manager #311).
  await windowManager.setSize(Size(width + 1, height));
  await windowManager.setSize(Size(width, height));
  await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
}

/// Minimize from fullscreen without leaving a restored flash when possible.
Future<void> minimizeAdminWindow() async {
  // window_manager refuses to minimize while fullscreen.
  if (await windowManager.isFullScreen()) {
    await windowManager.setFullScreen(false);
  }
  await windowManager.minimize();
}

Future<bool> isAdminWindowFilled() async {
  return await windowManager.isFullScreen() ||
      await windowManager.isMaximized();
}
