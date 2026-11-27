import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';
import '../shared_widgets/admin_sidebar.dart';
import '../shared_widgets/app_logo.dart';
import '../shared_widgets/menu_order_builder.dart';
import '../shared_widgets/top_bar.dart';
import 'analytics_screen.dart';
import 'daily_report_screen.dart';
import 'halls_tables_screen.dart';
import 'order_booth_screen.dart';
import 'orders_screen.dart';
import 'products_screen.dart';
import 'sales_screen.dart';
import 'settings_screen.dart';
import 'staff_management_screen.dart';
import 'users_screen.dart';

class AdminShell extends ConsumerStatefulWidget {
  const AdminShell({super.key});

  @override
  ConsumerState<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends ConsumerState<AdminShell> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final section = ref.watch(adminSectionProvider);
    final session = ref.watch(sessionProvider);
    final wide = MediaQuery.sizeOf(context).width >= 980;

    Widget body;
    String? hint;
    switch (section) {
      case AdminSection.booth:
        body = const OrderBoothScreen();
      case AdminSection.menu:
        body = const MenuOrderBuilder(title: 'Menu POS');
      case AdminSection.products:
        hint = 'Search products...';
        body = ProductsScreen(query: _search);
      case AdminSection.orders:
        hint = 'Search orders...';
        body = OrdersScreen(query: _search);
      case AdminSection.sales:
        body = const SalesScreen();
      case AdminSection.dailyReport:
        body = const DailyReportScreen();
      case AdminSection.analytics:
        body = const AnalyticsScreen();
      case AdminSection.users:
        body = const UsersScreen();
      case AdminSection.staff:
        body = const StaffManagementScreen();
      case AdminSection.tables:
        body = const HallsTablesScreen();
      case AdminSection.settings:
        hint = 'Search settings...';
        body = SettingsScreen(query: _search);
    }

    final content = Column(
      children: [
        AdminTopBar(
          searchHint: hint,
          onSearch: hint == null ? null : (v) => setState(() => _search = v),
        ),
        Expanded(child: body),
      ],
    );

    return Scaffold(
      backgroundColor: TillColors.canvas,
      drawer: wide
          ? null
          : Drawer(
              backgroundColor: TillColors.sidebar,
              child: AdminSidebar(
                section: section,
                userName: session.name ?? 'Admin User',
                onSelect: (s) {
                  ref.read(adminSectionProvider.notifier).state = s;
                  Navigator.pop(context);
                },
                onLogout: () => ref.read(sessionProvider.notifier).logout(),
              ),
            ),
      appBar: wide
          ? null
          : AppBar(
              title: const Row(
                children: [
                  AppLogo.header(),
                  SizedBox(width: 10),
                  Text('Admin'),
                ],
              ),
              actions: const [
                Padding(
                  padding: EdgeInsets.only(right: 12),
                  child: SizedBox.shrink(),
                ),
              ],
            ),
      body: Row(
        children: [
          if (wide)
            AdminSidebar(
              section: section,
              userName: session.name ?? 'Admin User',
              onSelect: (s) =>
                  ref.read(adminSectionProvider.notifier).state = s,
              onLogout: () => ref.read(sessionProvider.notifier).logout(),
            ),
          Expanded(child: content),
        ],
      ),
    );
  }
}
