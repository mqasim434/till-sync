import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';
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

typedef AdminModuleBuilder = Widget Function({required String query});

class AdminModule {
  const AdminModule({
    required this.id,
    required this.label,
    required this.icon,
    required this.color,
    required this.section,
    required this.builder,
    this.iconColor,
    this.dock = false,
    this.addOn = false,
    this.searchHint,
  });

  final String id;
  final String label;
  final IconData icon;
  final Color color;
  final Color? iconColor;
  final AdminSection section;
  final AdminModuleBuilder builder;
  final bool dock;
  final bool addOn;
  final String? searchHint;
}

/// Single registry for launcher tiles, dock, and AppWindow content.
/// Later: filter by license / per-user allowed apps.
List<AdminModule> adminModules() => [
      AdminModule(
        id: 'booth',
        label: 'Order booth',
        icon: LucideIcons.store,
        color: TsModules.orderBooth,
        iconColor: TsColors.onAccent,
        section: AdminSection.booth,
        dock: true,
        builder: ({required String query}) => const OrderBoothScreen(),
      ),
      AdminModule(
        id: 'menu',
        label: 'Menu',
        icon: LucideIcons.bookOpen,
        color: TsModules.menu,
        section: AdminSection.menu,
        builder: ({required String query}) => const MenuOrderBuilder(title: 'Menu POS'),
      ),
      AdminModule(
        id: 'products',
        label: 'Products',
        icon: LucideIcons.package,
        color: TsModules.products,
        section: AdminSection.products,
        searchHint: 'Search products…',
        builder: ({required String query}) => ProductsScreen(query: query),
      ),
      AdminModule(
        id: 'orders',
        label: 'Orders',
        icon: LucideIcons.clipboardList,
        color: TsModules.orders,
        section: AdminSection.orders,
        dock: true,
        searchHint: 'Search order no, table or customer…',
        builder: ({required String query}) => OrdersScreen(query: query),
      ),
      AdminModule(
        id: 'sales',
        label: 'Sales',
        icon: LucideIcons.barChart3,
        color: TsModules.sales,
        section: AdminSection.sales,
        dock: true,
        builder: ({required String query}) => const SalesScreen(),
      ),
      AdminModule(
        id: 'dailyReport',
        label: 'Daily report',
        icon: LucideIcons.fileText,
        color: TsModules.dailyReport,
        section: AdminSection.dailyReport,
        builder: ({required String query}) => const DailyReportScreen(),
      ),
      AdminModule(
        id: 'analytics',
        label: 'Analytics',
        icon: LucideIcons.lineChart,
        color: TsModules.analytics,
        section: AdminSection.analytics,
        builder: ({required String query}) => const AnalyticsScreen(),
      ),
      AdminModule(
        id: 'tables',
        label: 'Tables',
        icon: LucideIcons.layoutGrid,
        color: TsModules.tables,
        section: AdminSection.tables,
        searchHint: 'Search tables or halls…',
        builder: ({required String query}) => HallsTablesScreen(query: query),
      ),
      AdminModule(
        id: 'stock',
        label: 'Stock',
        icon: LucideIcons.flame,
        color: TsModules.kitchen,
        section: AdminSection.stock,
        searchHint: 'Search ingredients…',
        builder: ({required String query}) => StockScreen(query: query),
      ),
      AdminModule(
        id: 'staff',
        label: 'Staff',
        icon: LucideIcons.users,
        color: TsModules.staff,
        section: AdminSection.staff,
        searchHint: 'Search employees…',
        builder: ({required String query}) => StaffManagementScreen(query: query),
      ),
      AdminModule(
        id: 'users',
        label: 'Users',
        icon: LucideIcons.shieldCheck,
        color: TsModules.users,
        section: AdminSection.users,
        searchHint: 'Search users…',
        builder: ({required String query}) => UsersScreen(query: query),
      ),
      AdminModule(
        id: 'expenses',
        label: 'Expenses',
        icon: LucideIcons.receipt,
        color: TsModules.dailyReport,
        section: AdminSection.expenses,
        builder: ({required String query}) => const ExpensesScreen(),
      ),
      AdminModule(
        id: 'settings',
        label: 'Settings',
        icon: LucideIcons.slidersHorizontal,
        color: TsModules.settings,
        section: AdminSection.settings,
        dock: true,
        searchHint: 'Search settings…',
        builder: ({required String query}) => SettingsScreen(query: query),
      ),
      AdminModule(
        id: 'rider',
        label: 'Rider',
        icon: LucideIcons.bike,
        color: TsModules.rider,
        section: AdminSection.settings,
        addOn: true,
        builder: ({required String query}) => const SizedBox.shrink(),
      ),
    ];

AdminModule? moduleById(String id) {
  for (final m in adminModules()) {
    if (m.id == id) return m;
  }
  return null;
}

AdminModule? moduleBySection(AdminSection section) {
  for (final m in adminModules()) {
    if (!m.addOn && m.section == section) return m;
  }
  return null;
}