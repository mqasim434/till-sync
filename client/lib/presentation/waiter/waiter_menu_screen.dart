import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';
import '../../theme/app_theme.dart';
import '../shared_widgets/menu_order_builder.dart';
import '../shared_widgets/status_bar.dart';

class WaiterMenuScreen extends ConsumerWidget {
  const WaiterMenuScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(sessionProvider).name ?? 'Waiter';
    return Scaffold(
      backgroundColor: TillColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Menu', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
                        Text(name, style: const TextStyle(color: TillColors.muted, fontSize: 13)),
                      ],
                    ),
                  ),
                  const ConnectionStatusBar(),
                  TextButton(
                    onPressed: () => ref.read(sessionProvider.notifier).logout(),
                    child: const Text('Sign out'),
                  ),
                ],
              ),
            ),
            const Expanded(
              child: MenuOrderBuilder(
                title: 'Menu',
                showPageTitle: false,
                compact: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
