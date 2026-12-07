import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';

class TillMenuBar extends StatelessWidget {
  const TillMenuBar({
    super.key,
    required this.restaurantName,
    this.screenName,
    this.leftExtra,
    this.trailing = const [],
    this.blur,
    this.onMinimise,
    this.onMaximise,
    this.onExit,
    this.isMaximised = true,
  });

  final String restaurantName;
  final String? screenName;
  final Widget? leftExtra;
  final List<Widget> trailing;
  final bool? blur;

  /// Window chrome: minimise / maximise-restore / close.
  final VoidCallback? onMinimise;
  final VoidCallback? onMaximise;
  final VoidCallback? onExit;

  /// When true, show restore icon; when false, show maximise square.
  final bool isMaximised;

  static bool get _defaultBlur {
    if (kIsWeb) return false;
    return defaultTargetPlatform != TargetPlatform.android;
  }

  bool get _hasChrome =>
      onMinimise != null || onMaximise != null || onExit != null;

  @override
  Widget build(BuildContext context) {
    final useBlur = blur ?? _defaultBlur;
    final width = MediaQuery.sizeOf(context).width;

    Widget content = Container(
      width: width,
      height: TsSize.menuBarHeight,
      decoration: const BoxDecoration(
        color: TsColors.glassFill,
        border: Border(bottom: BorderSide(color: TsColors.glassBorderSoft)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: TsSpace.s20),
      child: Row(
        children: [
          _BrandMark(),
          const SizedBox(width: TsSpace.s8),
          Text(
            'TillSync',
            style: TsText.h3.copyWith(color: Colors.white, fontSize: 14),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (screenName != null && screenName!.isNotEmpty) ...[
            const SizedBox(width: TsSpace.s18),
            Text(
              screenName!,
              style: TsText.label.copyWith(color: TsColors.glassText2),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(width: TsSpace.s18),
          Text(
            restaurantName,
            style: TsText.label.copyWith(color: const Color(0xD9FFFFFF)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (leftExtra != null) ...[
            const SizedBox(width: TsSpace.s18),
            leftExtra!,
          ],
          const Spacer(),
          for (var i = 0; i < trailing.length; i++) ...[
            if (i > 0) const SizedBox(width: TsSpace.s16),
            trailing[i],
          ],
          if (_hasChrome) ...[
            const SizedBox(width: TsSpace.s16),
            _WindowChrome(
              onMinimise: onMinimise,
              onMaximise: onMaximise,
              onExit: onExit,
              isMaximised: isMaximised,
            ),
          ],
        ],
      ),
    );

    if (!useBlur) return content;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: content,
      ),
    );
  }
}

class _WindowChrome extends StatelessWidget {
  const _WindowChrome({
    this.onMinimise,
    this.onMaximise,
    this.onExit,
    required this.isMaximised,
  });

  final VoidCallback? onMinimise;
  final VoidCallback? onMaximise;
  final VoidCallback? onExit;
  final bool isMaximised;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onMinimise != null)
          _ChromeBtn(
            tooltip: 'Minimise',
            icon: LucideIcons.minus,
            onTap: onMinimise!,
          ),
        if (onMaximise != null) ...[
          const SizedBox(width: 2),
          _ChromeBtn(
            tooltip: isMaximised ? 'Restore' : 'Maximise',
            icon: isMaximised ? LucideIcons.copy : LucideIcons.square,
            onTap: onMaximise!,
          ),
        ],
        if (onExit != null) ...[
          const SizedBox(width: 2),
          _ChromeBtn(
            tooltip: 'Close',
            icon: LucideIcons.x,
            onTap: onExit!,
            danger: true,
          ),
        ],
      ],
    );
  }
}

class _ChromeBtn extends StatelessWidget {
  const _ChromeBtn({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.danger = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          hoverColor: danger
              ? const Color(0x33E11D48)
              : const Color(0x22FFFFFF),
          child: SizedBox(
            width: 40,
            height: 32,
            child: Icon(
              icon,
              size: 15,
              color: danger ? const Color(0xFFFFB4B4) : const Color(0xE6FFFFFF),
              weight: 1.5,
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: TsColors.accent,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        'T',
        style: TsText.captionStrong.copyWith(
          color: TsColors.onAccent,
          fontSize: 11,
          height: 1,
        ),
      ),
    );
  }
}