import 'package:flutter/material.dart';

import '../../domain/models/models.dart';
import '../../presentation/shared_widgets/admin_sidebar.dart';
import '../../presentation/shared_widgets/top_bar.dart';
import '../theme/app_colors.dart';

/// Desktop admin chrome: ink sidebar (248) + white top bar (64) + content.
class AppShell extends StatelessWidget {
  const AppShell({
    super.key,
    required this.section,
    required this.userName,
    required this.onSelect,
    required this.body,
    this.onLogout,
    this.searchHint,
    this.onSearch,
    this.venueName = 'TillSync',
    this.wideBreakpoint = 980,
  });

  final AdminSection section;
  final String userName;
  final ValueChanged<AdminSection> onSelect;
  final Widget body;
  final VoidCallback? onLogout;
  final String? searchHint;
  final ValueChanged<String>? onSearch;
  final String venueName;
  final double wideBreakpoint;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= wideBreakpoint;

    final content = Column(
      children: [
        AdminTopBar(searchHint: searchHint, onSearch: onSearch),
        Expanded(child: body),
      ],
    );

    AdminSidebar buildSidebar({required ValueChanged<AdminSection> select}) {
      return AdminSidebar(
        section: section,
        userName: userName,
        onSelect: select,
        onLogout: onLogout,
        venueName: venueName,
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      drawer: wide
          ? null
          : Drawer(
              backgroundColor: AppColors.ink,
              width: AdminSidebar.width,
              child: Builder(
                builder: (drawerContext) => buildSidebar(
                  select: (s) {
                    onSelect(s);
                    Navigator.pop(drawerContext);
                  },
                ),
              ),
            ),
      appBar: wide
          ? null
          : AppBar(
              backgroundColor: AppColors.surface,
              foregroundColor: AppColors.text,
              title: Text(
                venueName,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
            ),
      body: Row(
        children: [
          if (wide) buildSidebar(select: onSelect),
          Expanded(child: content),
        ],
      ),
    );
  }
}
