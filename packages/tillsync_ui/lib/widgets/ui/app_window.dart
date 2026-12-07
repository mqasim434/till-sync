import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';

class AppWindow extends StatelessWidget {
  const AppWindow({
    super.key,
    required this.title,
    required this.child,
    this.icon,
    this.iconColor,
    this.onMinimise,
    this.onMaximise,
    this.onClose,
    this.width,
    this.height,
  });

  final String title;
  final Widget child;
  final IconData? icon;
  final Color? iconColor;
  final VoidCallback? onMinimise;
  final VoidCallback? onMaximise;
  final VoidCallback? onClose;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: TsColors.surface,
      elevation: 0,
      shadowColor: Colors.transparent,
      borderRadius: BorderRadius.circular(TsRadius.window),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: width,
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: TsSize.titleBarHeight,
              color: TsColors.titleBar,
              padding: const EdgeInsets.symmetric(horizontal: TsSpace.s14),
              child: Row(
                children: [
                  if (icon != null) ...[
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: iconColor ?? TsColors.accent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        icon,
                        size: 16,
                        color: (iconColor ?? TsColors.accent) == TsColors.accent
                            ? TsColors.onAccent
                            : Colors.white,
                      ),
                    ),
                    const SizedBox(width: TsSpace.s10),
                  ],
                  Expanded(
                    child: Text(
                      title,
                      style: TsText.h3,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _ChromeButton(icon: LucideIcons.minus, onTap: onMinimise, tooltip: 'Minimise'),
                  const SizedBox(width: TsSpace.s4),
                  _ChromeButton(icon: LucideIcons.square, onTap: onMaximise, tooltip: 'Maximise'),
                  const SizedBox(width: TsSpace.s4),
                  _ChromeButton(icon: LucideIcons.x, onTap: onClose, tooltip: 'Close'),
                ],
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

class _ChromeButton extends StatelessWidget {
  const _ChromeButton({required this.icon, this.onTap, this.tooltip});

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final btn = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: TsSize.touchTarget,
        height: TsSize.touchTarget,
        child: Icon(icon, size: 16, color: TsColors.textSecondary),
      ),
    );
    if (tooltip == null) return btn;
    return Tooltip(message: tooltip!, child: btn);
  }
}