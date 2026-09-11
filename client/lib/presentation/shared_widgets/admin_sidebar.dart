import 'package:flutter/material.dart';

import '../../domain/models/models.dart';
import '../../theme/app_theme.dart';

class AdminSidebar extends StatelessWidget {
  const AdminSidebar({
    super.key,
    required this.section,
    required this.userName,
    required this.onSelect,
    this.onLogout,
  });

  final AdminSection section;
  final String userName;
  final ValueChanged<AdminSection> onSelect;
  final VoidCallback? onLogout;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 260,
      color: TillColors.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 24, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Jugno Sajji',
                  style: TextStyle(
                    color: Color(0xFFFEFCFF),
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.24,
                    height: 32 / 24,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'Best Sajji in Town',
                  style: TextStyle(
                    color: TillColors.sidebarMuted,
                    fontSize: 14,
                    height: 20 / 14,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0x33C6C6CD)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _item(
                  AdminSection.booth,
                  Icons.dashboard_outlined,
                  'Order booth',
                ),
                _item(
                  AdminSection.menu,
                  Icons.restaurant_menu_outlined,
                  'Menu',
                ),
                _item(
                  AdminSection.products,
                  Icons.inventory_2_outlined,
                  'Products',
                ),
                _item(
                  AdminSection.orders,
                  Icons.receipt_long_outlined,
                  'Orders',
                ),
                _item(
                  AdminSection.analytics,
                  Icons.bar_chart_outlined,
                  'Analytics',
                ),
                _item(AdminSection.users, Icons.groups_outlined, 'Users'),
                _item(
                  AdminSection.settings,
                  Icons.settings_outlined,
                  'Settings',
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0x33C6C6CD)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 17, 16, 16),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.asset(
                    'assets/menu/admin-avatar.jpeg',
                    width: 40,
                    height: 40,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      width: 40,
                      height: 40,
                      color: const Color(0xFF1E293B),
                      child: const Icon(Icons.person, color: Colors.white70),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: InkWell(
                    onTap: onLogout,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          userName,
                          style: const TextStyle(
                            color: Color(0xFFFEFCFF),
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const Text(
                          'Sign out',
                          style: TextStyle(
                            color: TillColors.sidebarMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _item(AdminSection value, IconData icon, String label) {
    final active = section == value;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: active ? TillColors.primaryBright : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: () => onSelect(value),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: active
                  ? Border.all(color: TillColors.primary, width: 2)
                  : null,
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: active
                      ? Colors.white
                      : TillColors.sidebarMuted.withValues(alpha: 0.7),
                ),
                const SizedBox(width: 16),
                Text(
                  label,
                  style: TextStyle(
                    color: active
                        ? const Color(0xFFFEFCFF)
                        : TillColors.sidebarMuted.withValues(alpha: 0.7),
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
