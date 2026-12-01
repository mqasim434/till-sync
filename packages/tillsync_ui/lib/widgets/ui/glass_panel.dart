import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';

/// Frosted panel for wallpaper chrome. Blur on by default except Android.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.blur,
    this.padding,
    this.borderRadius,
    this.width,
    this.height,
  });

  final Widget child;

  /// When null: blur on Windows/desktop, off on Android.
  final bool? blur;
  final EdgeInsetsGeometry? padding;
  final BorderRadius? borderRadius;
  final double? width;
  final double? height;

  static bool get defaultBlur {
    if (kIsWeb) return false;
    return defaultTargetPlatform != TargetPlatform.android;
  }

  @override
  Widget build(BuildContext context) {
    final useBlur = blur ?? defaultBlur;
    final radius = borderRadius ?? BorderRadius.circular(TsRadius.panel);
    final decoration = BoxDecoration(
      color: TsColors.glassFill,
      borderRadius: radius,
      border: Border.all(color: TsColors.glassBorder),
    );

    Widget content = Container(
      width: width,
      height: height,
      padding: padding,
      decoration: decoration,
      child: child,
    );

    if (!useBlur) return ClipRRect(borderRadius: radius, child: content);

    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: content,
      ),
    );
  }
}