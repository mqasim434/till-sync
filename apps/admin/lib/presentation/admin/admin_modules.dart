import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';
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
    required this.moduleId,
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

  /// License catalog id (`core`, `tables`, …). Settings always treated as core.
  final String moduleId;
}

/// Single registry for launcher tiles, dock, and AppWindow content.
List<AdminModule> adminModules() => [
      AdminModule(
        id: 'booth',
        label: 'Order booth',
        icon: LucideIcons.store,
        color: TsModules.orderBooth,
        iconColor: TsColors.onAccent,
        section: AdminSection.booth,
        moduleId: 'core',
        dock: true,
        builder: ({required String query}) => const OrderBoothScreen(),
      ),
      AdminModule(
        id: 'menu',
        label: 'Menu',
        icon: LucideIcons.bookOpen,
        color: TsModules.menu,
        section: AdminSection.menu,
        moduleId: 'core',
        builder: ({required String query}) => const MenuOrderBuilder(title: 'Menu POS'),
      ),
      AdminModule(
        id: 'products',
        label: 'Products',
        icon: LucideIcons.package,
        color: TsModules.products,
        section: AdminSection.products,
        moduleId: 'core',
        searchHint: 'Search products…',
        builder: ({required String query}) => ProductsScreen(query: query),
      ),
      AdminModule(
        id: 'orders',
        label: 'Orders',
        icon: LucideIcons.clipboardList,
        color: TsModules.orders,
        section: AdminSection.orders,
        moduleId: 'core',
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
        moduleId: 'reports',
        dock: true,
        builder: ({required String query}) => const SalesScreen(),
      ),
      AdminModule(
        id: 'dailyReport',
        label: 'Daily report',
        icon: LucideIcons.fileText,
        color: TsModules.dailyReport,
        section: AdminSection.dailyReport,
        moduleId: 'core',
        builder: ({required String query}) => const DailyReportScreen(),
      ),
      AdminModule(
        id: 'analytics',
        label: 'Analytics',
        icon: LucideIcons.lineChart,
        color: TsModules.analytics,
        section: AdminSection.analytics,
        moduleId: 'reports',
        builder: ({required String query}) => const AnalyticsScreen(),
      ),
      AdminModule(
        id: 'tables',
        label: 'Tables',
        icon: LucideIcons.layoutGrid,
        color: TsModules.tables,
        section: AdminSection.tables,
        moduleId: 'tables',
        searchHint: 'Search tables or halls…',
        builder: ({required String query}) => HallsTablesScreen(query: query),
      ),
      AdminModule(
        id: 'stock',
        label: 'Stock',
        icon: LucideIcons.flame,
        color: TsModules.kitchen,
        section: AdminSection.stock,
        moduleId: 'inventory',
        searchHint: 'Search ingredients…',
        builder: ({required String query}) => StockScreen(query: query),
      ),
      AdminModule(
        id: 'staff',
        label: 'Staff',
        icon: LucideIcons.users,
        color: TsModules.staff,
        section: AdminSection.staff,
        moduleId: 'staff',
        searchHint: 'Search employees…',
        builder: ({required String query}) => StaffManagementScreen(query: query),
      ),
      AdminModule(
        id: 'users',
        label: 'Users',
        icon: LucideIcons.shieldCheck,
        color: TsModules.users,
        section: AdminSection.users,
        moduleId: 'core',
        searchHint: 'Search users…',
        builder: ({required String query}) => UsersScreen(query: query),
      ),
      AdminModule(
        id: 'expenses',
        label: 'Expenses',
        icon: LucideIcons.receipt,
        color: TsModules.dailyReport,
        section: AdminSection.expenses,
        moduleId: 'expenses',
        builder: ({required String query}) => const ExpensesScreen(),
      ),
      AdminModule(
        id: 'settings',
        label: 'Settings',
        icon: LucideIcons.slidersHorizontal,
        color: TsModules.settings,
        section: AdminSection.settings,
        moduleId: 'core',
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
        moduleId: 'rider',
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

/// Launcher / dock visibility from license + per-user allowed apps.
List<AdminModule> visibleLauncherModules({
  required bool Function(String moduleId) isLicensed,
  required List<String>? userAllowedModules,
  required bool isAdmin,
}) {
  final out = <AdminModule>[];
  for (final m in adminModules()) {
    if (m.id == 'settings') {
      if (isAdmin) out.add(m);
      continue;
    }
    if (m.moduleId == 'rider' || m.addOn) {
      // Reserved / explicit add-ons: dashed tile only when not active.
      if (!isLicensed(m.moduleId)) {
        out.add(m.copyAsAddOn());
      }
      continue;
    }

    final licensed = isLicensed(m.moduleId);
    final userOk = userAllowedModules == null ||
        userAllowedModules.contains(m.moduleId) ||
        userAllowedModules.contains(m.id);

    if (licensed && userOk) {
      out.add(m);
    } else if (!licensed && !isReservedModuleId(m.moduleId)) {
      // Sellable but not in license → dashed add-on.
      out.add(m.copyAsAddOn());
    }
    // Reserved (except rider handled above) stay off the launcher.
  }
  return out;
}

bool isReservedModuleId(String id) {
  return id == 'rider' ||
      id == 'online_ordering' ||
      id.startsWith('tax_');
}

extension on AdminModule {
  AdminModule copyAsAddOn() => AdminModule(
        id: id,
        label: label,
        icon: icon,
        color: color,
        iconColor: iconColor,
        section: section,
        builder: builder,
        moduleId: moduleId,
        dock: false,
        addOn: true,
        searchHint: searchHint,
      );
}
