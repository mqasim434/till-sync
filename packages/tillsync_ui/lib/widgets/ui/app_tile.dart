import 'package:flutter/material.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';

class AppTile extends StatefulWidget {
  const AppTile({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    this.iconColor,
    this.onTap,
    this.addOn = false,
    this.tileSize,
    this.iconSize,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Color? iconColor;
  final VoidCallback? onTap;

  /// Dashed “not in license” style.
  final bool addOn;

  /// Override default [TsSize.launcherTile] (e.g. larger when desktop maximised).
  final double? tileSize;
  final double? iconSize;

  @override
  State<AppTile> createState() => _AppTileState();
}

class _AppTileState extends State<AppTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final fg = widget.iconColor ??
        (widget.addOn ? const Color(0xCCFFFFFF) : Colors.white);
    final tile = widget.tileSize ?? TsSize.launcherTile;
    final iconSz = widget.iconSize ?? TsSize.launcherIcon;
    final labelWidth = tile + 20;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: widget.onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: labelWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                transform: Matrix4.translationValues(0, _hover ? -2 : 0, 0),
                width: tile,
                height: tile,
                decoration: BoxDecoration(
                  color: widget.addOn ? const Color(0x0FFFFFFF) : widget.color,
                  borderRadius: BorderRadius.circular(TsRadius.tile),
                  border: widget.addOn
                      ? Border.all(
                          color: const Color(0x73FFFFFF),
                          width: 1.5,
                          strokeAlign: BorderSide.strokeAlignInside,
                        )
                      : null,
                ),
                alignment: Alignment.center,
                child: Icon(widget.icon, size: iconSz, color: fg),
              ),
              const SizedBox(height: TsSpace.s10),
              SizedBox(
                height: 18,
                child: Text(
                  widget.label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TsText.label.copyWith(
                    color: Colors.white,
                    height: 1.1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}