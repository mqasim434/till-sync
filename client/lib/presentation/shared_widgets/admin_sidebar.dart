import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../ui/theme/app_colors.dart';
import 'app_logo.dart';

class AdminSidebar extends ConsumerWidget {
  const AdminSidebar({
    super.key,
    required this.section,
    required this.userName,
    required this.onSelect,
    this.onLogout,
    this.venueName = 'TillSync',
  });

  static const width = 248.0;

  final AdminSection section;
  final String userName;
  final ValueChanged<AdminSection> onSelect;
  final VoidCallback? onLogout;
  final String venueName;

  int _openBoothCount(List<Order> orders) {
    final now = DateTime.now();
    var n = 0;
    for (final o in orders) {
      if (o.isCancelled || o.isPaid) continue;
      final created = DateTime.tryParse(o.createdAt)?.toLocal();
      if (created == null) continue;
      if (created.year != now.year || created.month != now.month || created.day != now.day) {
        continue;
      }
      n++;
    }
    return n;
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'AD';
    if (parts.length == 1) {
      final s = parts.first;
      return (s.length >= 2 ? s.substring(0, 2) : s).toUpperCase();
    }
    return ('${parts.first[0]}${parts.last[0]}').toUpperCase();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(ordersProvider).maybeWhen(data: (v) => v, orElse: () => <Order>[]);
    final openCount = _openBoothCount(orders);

    return Container(
      width: width,
      color: AppColors.ink,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            child: Row(
              children: [
                ClipOval(
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Image.asset(
                      AppLogo.assetPath,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        color: const Color(0xFF2A2D35),
                        alignment: Alignment.center,
                        child: const Icon(Icons.storefront, color: Colors.white70, size: 22),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        venueName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Text(
                        'Counter terminal',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12,
                          color: Color(0xFF9A9DA6),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              children: [
                const _GroupLabel('Service'),
                _NavItem(
                  section: AdminSection.booth,
                  current: section,
                  icon: Icons.grid_view_rounded,
                  label: 'Order booth',
                  badge: openCount > 0 ? openCount : null,
                  onSelect: onSelect,
                ),
                _NavItem(
                  section: AdminSection.menu,
                  current: section,
                  icon: Icons.restaurant_menu_outlined,
                  label: 'Menu POS',
                  onSelect: onSelect,
                ),
                _NavItem(
                  section: AdminSection.orders,
                  current: section,
                  icon: Icons.receipt_long_outlined,
                  label: 'Orders',
                  onSelect: onSelect,
                ),
                _NavItem(
                  section: AdminSection.tables,
                  current: section,
                  icon: Icons.table_restaurant_outlined,
                  label: 'Tables',
                  onSelect: onSelect,
                ),
                const _GroupLabel('Catalog'),
                _NavItem(
                  section: AdminSection.products,
                  current: section,
                  icon: Icons.inventory_2_outlined,
                  label: 'Products',
                  onSelect: onSelect,
                ),
                _NavItem(
                  section: AdminSection.stock,
                  current: section,
                  icon: Icons.kitchen_outlined,
                  label: 'Stock',
                  onSelect: onSelect,
                ),
                const _GroupLabel('Insights'),
                _NavItem(
                  section: AdminSection.sales,
                  current: section,
                  icon: Icons.payments_outlined,
                  label: 'Sales',
                  onSelect: onSelect,
                ),
                _NavItem(
                  section: AdminSection.dailyReport,
                  current: section,
                  icon: Icons.description_outlined,
                  label: 'Daily report',
                  onSelect: onSelect,
                ),
                _NavItem(
                  section: AdminSection.analytics,
                  current: section,
                  icon: Icons.show_chart_outlined,
                  label: 'Analytics',
                  onSelect: onSelect,
                ),
                _NavItem(
                  section: AdminSection.expenses,
                  current: section,
                  icon: Icons.receipt_long_outlined,
                  label: 'Expenses',
                  onSelect: onSelect,
                ),
                const _GroupLabel('Team'),
                _NavItem(
                  section: AdminSection.users,
                  current: section,
                  icon: Icons.group_outlined,
                  label: 'Users',
                  onSelect: onSelect,
                ),
                _NavItem(
                  section: AdminSection.staff,
                  current: section,
                  icon: Icons.badge_outlined,
                  label: 'Staff',
                  onSelect: onSelect,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
            child: _NavItem(
              section: AdminSection.settings,
              current: section,
              icon: Icons.tune_outlined,
              label: 'Settings',
              onSelect: onSelect,
            ),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(12, 12, 12, 16),
            padding: const EdgeInsets.only(top: 12),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xFF23262E))),
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Color(0xFF2A2D35),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    _initials(userName),
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        userName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Text(
                        'Signed in',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12,
                          color: Color(0xFF9A9DA6),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Sign out',
                  onPressed: onLogout,
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  color: const Color(0xFFC9CBD1),
                  style: IconButton.styleFrom(
                    minimumSize: const Size(36, 36),
                    fixedSize: const Size(36, 36),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(12, text == 'Service' ? 8 : 16, 12, 6),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.08 * 11,
          color: Color(0xFF8C909A),
        ),
      ),
    );
  }
}

class _NavItem extends StatefulWidget {
  const _NavItem({
    required this.section,
    required this.current,
    required this.icon,
    required this.label,
    required this.onSelect,
    this.badge,
  });

  final AdminSection section;
  final AdminSection current;
  final IconData icon;
  final String label;
  final ValueChanged<AdminSection> onSelect;
  final int? badge;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.section == widget.current;
    final bg = active
        ? const Color(0xFF2B2420)
        : (_hover ? const Color(0xFF1D2027) : Colors.transparent);
    final fg = active ? Colors.white : const Color(0xFFC9CBD1);

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: () => widget.onSelect(widget.section),
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 40,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Icon(widget.icon, size: 18, color: fg),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.label,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: fg,
                        ),
                      ),
                    ),
                    if (widget.badge != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${widget.badge}',
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
