import 'package:flutter/material.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';

class SideNavItem {
  const SideNavItem({
    required this.id,
    required this.label,
    this.count,
  });

  final String id;
  final String label;
  final int? count;
}

class SideNav extends StatelessWidget {
  const SideNav({
    super.key,
    required this.items,
    required this.selectedId,
    required this.onSelect,
    this.width = TsSize.sideNavMin,
  });

  final List<SideNavItem> items;
  final String selectedId;
  final ValueChanged<String> onSelect;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width.clamp(TsSize.sideNavMin, TsSize.sideNavMax),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(TsSpace.s12, TsSpace.s16, TsSpace.s12, TsSpace.s16),
        itemCount: items.length,
        itemBuilder: (context, i) {
          final item = items[i];
          final selected = item.id == selectedId;
          return Padding(
            padding: const EdgeInsets.only(bottom: TsSpace.s4),
            child: Material(
              color: selected ? TsColors.segmentBg : Colors.transparent,
              borderRadius: BorderRadius.circular(TsRadius.button),
              child: InkWell(
                onTap: () => onSelect(item.id),
                borderRadius: BorderRadius.circular(TsRadius.button),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TsSpace.s12,
                    vertical: TsSpace.s10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TsText.label.copyWith(
                            color: selected ? TsColors.textPrimary : TsColors.textBody,
                            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                          ),
                        ),
                      ),
                      if (item.count != null)
                        Text(
                          '${item.count}',
                          style: TsText.caption.copyWith(color: TsColors.textMuted),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}