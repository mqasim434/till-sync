import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';
import 'waiter_menu_screen.dart';
import 'waiter_orders_screen.dart';

class WaiterShell extends ConsumerStatefulWidget {
  const WaiterShell({super.key});

  @override
  ConsumerState<WaiterShell> createState() => _WaiterShellState();
}

class _WaiterShellState extends ConsumerState<WaiterShell> {
  int _tab = 0;

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
  }

  /// Let popup routes finish closing before tearing down the logged-in tree.
  void _signOut() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(sessionProvider.notifier).logout();
    });
  }

  @override
  Widget build(BuildContext context) {
    final name = ref.watch(sessionProvider).name ?? 'Waiter';
    final titles = ["Menu", "Today's orders"];
    final wide = !isPhoneLayout(context);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Container(
              height: wide ? 60 : 56,
              padding: EdgeInsets.symmetric(horizontal: wide ? 20 : 16),
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  const AppLogo.header(),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      titles[_tab],
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.w700,
                        fontSize: wide ? 16 : 17,
                        color: AppColors.text,
                      ),
                    ),
                  ),
                  ConnectionChip(
                    compact: !wide,
                    onOpenOutbox: () => ref.read(syncControllerProvider).retryFailed(),
                  ),
                  if (wide) ...[
                    const SizedBox(width: 12),
                    Text(
                      name,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: () => _signOut(),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        side: const BorderSide(color: AppColors.borderStrong),
                        foregroundColor: AppColors.text,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: const Text(
                        'Sign out',
                        style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(width: 8),
                    PopupMenuButton<String>(
                      tooltip: 'Account: $name',
                      onSelected: (v) {
                        if (v == 'logout') _signOut();
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'name', enabled: false, child: Text(name)),
                        const PopupMenuItem(value: 'logout', child: Text('Sign out')),
                      ],
                      child: Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: AppColors.primaryTint,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          _initials(name),
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryHover,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: _tab,
                children: const [
                  WaiterMenuScreen(),
                  WaiterOrdersScreen(),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        height: wide ? 72 : 64,
        backgroundColor: AppColors.surface,
        indicatorColor: AppColors.primaryTint,
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          NavigationDestination(
            icon: Icon(Icons.restaurant_menu_outlined, color: _tab == 0 ? AppColors.primary : AppColors.textMuted),
            selectedIcon: const Icon(Icons.restaurant_menu, color: AppColors.primary),
            label: 'Menu',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined, color: _tab == 1 ? AppColors.primary : AppColors.textMuted),
            selectedIcon: const Icon(Icons.receipt_long, color: AppColors.primary),
            label: 'Orders',
          ),
        ],
      ),
    );
  }
}