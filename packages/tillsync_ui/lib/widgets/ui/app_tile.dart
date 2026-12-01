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
  });

  final String label;
  final IconData icon;
  final Color color;
  final Color? iconColor;
  final VoidCallback? onTap;

  /// Dashed “not in license” style.
  final bool addOn;

  @override
  State<AppTile> createState() => _AppTileState();
}

class _AppTileState extends State<AppTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final fg = widget.iconColor ??
        (widget.addOn ? const Color(0xCCFFFFFF) : Colors.white);

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: widget.onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 104,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                transform: Matrix4.translationValues(0, _hover ? -3 : 0, 0),
                width: TsSize.launcherTile,
                height: TsSize.launcherTile,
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
                child: Icon(widget.icon, size: TsSize.launcherIcon, color: fg),
              ),
              const SizedBox(height: TsSpace.s10),
              Text(
                widget.label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TsText.label.copyWith(color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }
}