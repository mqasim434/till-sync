import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';
import 'glass_panel.dart';

class TillDockItem {
  const TillDockItem({
    required this.icon,
    required this.color,
    this.iconColor,
    this.tooltip,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final Color? iconColor;
  final String? tooltip;
  final VoidCallback? onTap;
}

class TillDock extends StatelessWidget {
  const TillDock({
    super.key,
    required this.items,
    this.onLock,
    this.blur,
  });

  final List<TillDockItem> items;
  final VoidCallback? onLock;
  final bool? blur;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      blur: blur,
      borderRadius: BorderRadius.circular(22),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final item in items) ...[
            _DockButton(
              icon: item.icon,
              background: item.color,
              foreground: item.iconColor ?? Colors.white,
              tooltip: item.tooltip,
              onTap: item.onTap,
            ),
            const SizedBox(width: TsSpace.s8),
          ],
          _DockButton(
            icon: LucideIcons.lock,
            background: const Color(0x1FFFFFFF),
            foreground: Colors.white,
            tooltip: 'Lock',
            onTap: onLock,
          ),
        ],
      ),
    );
  }
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    required this.icon,
    required this.background,
    required this.foreground,
    this.tooltip,
    this.onTap,
  });

  final IconData icon;
  final Color background;
  final Color foreground;
  final String? tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final child = Material(
      color: background,
      borderRadius: BorderRadius.circular(TsRadius.dockItem),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TsRadius.dockItem),
        child: SizedBox(
          width: TsSize.dockTile,
          height: TsSize.dockTile,
          child: Icon(icon, size: 26, color: foreground),
        ),
      ),
    );
    if (tooltip == null) return child;
    return Tooltip(message: tooltip!, child: child);
  }
}