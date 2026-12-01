import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

class WaiterMenuScreen extends ConsumerWidget {
  const WaiterMenuScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const MenuOrderBuilder(
      title: 'Menu',
      showPageTitle: false,
      compact: true,
    );
  }
}
