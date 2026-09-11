import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'status_bar.dart';

class AdminTopBar extends StatelessWidget {
  const AdminTopBar({
    super.key,
    this.searchHint,
    this.onSearch,
  });

  final String? searchHint;
  final ValueChanged<String>? onSearch;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: const BoxDecoration(
        color: TillColors.canvas,
        border: Border(bottom: BorderSide(color: Color(0x4DC6C6CD))),
      ),
      child: Row(
        children: [
          if (searchHint != null)
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: TextField(
                  onChanged: onSearch,
                  decoration: InputDecoration(
                    hintText: searchHint,
                    prefixIcon: const Icon(Icons.search, size: 20, color: TillColors.muted),
                    filled: true,
                    fillColor: Colors.white,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                ),
              ),
            )
          else
            const Spacer(),
          const ConnectionStatusBar(),
          const SizedBox(width: 12),
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.notifications_none_rounded, color: TillColors.muted),
          ),
          const Icon(Icons.account_circle_outlined, color: TillColors.muted, size: 28),
        ],
      ),
    );
  }
}
