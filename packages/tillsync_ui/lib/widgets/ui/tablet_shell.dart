import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';
import 'status_pill.dart';
import 'till_wallpaper.dart';

class TabletShell extends StatelessWidget {
  const TabletShell({
    super.key,
    required this.title,
    required this.child,
    this.userName,
    this.online = true,
    this.onHome,
  });

  final String title;
  final Widget child;
  final String? userName;
  final bool online;
  final VoidCallback? onHome;

  @override
  Widget build(BuildContext context) {
    return TillWallpaper(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 64,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: TsSpace.s16),
              child: Row(
                children: [
                  IconButton(
                    onPressed: onHome,
                    icon: const Icon(LucideIcons.home, color: Colors.white, size: 22),
                    tooltip: 'Home',
                  ),
                  const SizedBox(width: TsSpace.s8),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TsText.h3Large.copyWith(color: Colors.white),
                    ),
                  ),
                  if (userName != null && userName!.isNotEmpty) ...[
                    StatusPill(label: userName!, tone: StatusPillTone.gray),
                    const SizedBox(width: TsSpace.s8),
                  ],
                  StatusPill(
                    label: online ? 'Online' : 'Offline',
                    tone: online ? StatusPillTone.green : StatusPillTone.red,
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(TsSpace.s16, 0, TsSpace.s16, TsSpace.s16),
              child: Material(
                color: TsColors.surface,
                borderRadius: BorderRadius.circular(TsRadius.tabletPanel),
                clipBehavior: Clip.antiAlias,
                child: child,
              ),
            ),
          ),
        ],
      ),
    );
  }
}