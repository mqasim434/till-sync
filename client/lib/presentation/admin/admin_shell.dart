import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../ui/widgets/app_shell.dart';
import '../shared_widgets/menu_order_builder.dart';
import 'analytics_screen.dart';
import 'daily_report_screen.dart';
import 'expenses_screen.dart';
import 'halls_tables_screen.dart';
import 'order_booth_screen.dart';
import 'orders_screen.dart';
import 'products_screen.dart';
import 'sales_screen.dart';
import 'settings_screen.dart';
import 'staff_management_screen.dart';
import 'stock_screen.dart';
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

    Widget body;
    String? hint;
    switch (section) {
      case AdminSection.booth:
        body = const OrderBoothScreen();
      case AdminSection.menu:
        body = const MenuOrderBuilder(title: 'Menu POS');
      case AdminSection.products:
        hint = 'Search products…';
        body = ProductsScreen(query: _search);
      case AdminSection.stock:
        hint = 'Search ingredients…';
        body = StockScreen(query: _search);
      case AdminSection.orders:
        hint = 'Search order no, table or customer…';
        body = OrdersScreen(query: _search);
      case AdminSection.sales:
        body = const SalesScreen();
      case AdminSection.dailyReport:
        body = const DailyReportScreen();
      case AdminSection.analytics:
        body = const AnalyticsScreen();
      case AdminSection.expenses:
        body = const ExpensesScreen();
      case AdminSection.users:
        hint = 'Search users…';
        body = UsersScreen(query: _search);
      case AdminSection.staff:
        hint = 'Search employees…';
        body = StaffManagementScreen(query: _search);
      case AdminSection.tables:
        hint = 'Search tables or halls…';
        body = HallsTablesScreen(query: _search);
      case AdminSection.settings:
        hint = 'Search settings…';
        body = SettingsScreen(query: _search);
    }

    return AppShell(
      section: section,
      userName: session.name ?? 'Admin',
      searchHint: hint ?? 'Search orders, products, tables…',
      onSearch: hint == null ? null : (v) => setState(() => _search = v),
      onSelect: (s) {
        setState(() => _search = '');
        ref.read(adminSectionProvider.notifier).state = s;
      },
      onLogout: () => ref.read(sessionProvider.notifier).logout(),
      body: body,
    );
  }
}
