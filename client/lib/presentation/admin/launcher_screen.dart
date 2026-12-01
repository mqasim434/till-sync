import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'dart:io' show exit, Platform;

import 'package:flutter/foundation.dart';
import 'package:window_manager/window_manager.dart';

import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../theme/tillsync_tokens.dart';
import '../shared_widgets/ui/ui.dart';
import 'admin_modules.dart';

class LauncherScreen extends ConsumerStatefulWidget {
  const LauncherScreen({
    super.key,
    required this.onOpenModule,
    required this.onLock,
  });

  final ValueChanged<String> onOpenModule;
  final VoidCallback onLock;

  @override
  ConsumerState<LauncherScreen> createState() => _LauncherScreenState();
}

class _LauncherScreenState extends ConsumerState<LauncherScreen> {
  String _restaurant = 'TillSync';
  bool _isFullScreen = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadRestaurant();
      _syncFullScreenFlag();
    });
  }

  Future<void> _syncFullScreenFlag() async {
    if (kIsWeb || !Platform.isWindows) return;
    try {
      final full = await windowManager.isFullScreen();
      if (mounted) setState(() => _isFullScreen = full);
    } catch (_) {}
  }

  Future<void> _loadRestaurant() async {
    try {
      final session = ref.read(sessionProvider);
      final host = session.hostBaseUrl;
      if (host == null || host.isEmpty) return;
      final api = ref.read(apiClientProvider)..setBaseUrl(host);
      if (session.userId != null && session.role != null) {
        api.setAuth(userId: session.userId!, role: session.role!.name);
      }
      final settings = await api.fetchSettings();
      if (!mounted) return;
      setState(() {
        _restaurant = settings.restaurantName.trim().isEmpty
            ? 'TillSync'
            : settings.restaurantName.trim();
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final orders = ref
        .watch(ordersProvider)
        .maybeWhen(data: (v) => v, orElse: () => const <Order>[]);
    final floor = ref.watch(floorPlanProvider);
    final sync = ref.watch(connectionStatusProvider);
    final currency = ref.watch(currencyProvider);

    final today = DateTime.now();
    final ymd = DateFormat('yyyy-MM-dd').format(today);
    final todays = orders.where((o) {
      if (o.isCancelled) return false;
      return o.createdAt.startsWith(ymd) ||
          (o.paidAt?.startsWith(ymd) ?? false);
    }).toList();
    final paid = todays.where((o) => o.isPaid).toList();
    final open = todays.where((o) => !o.isPaid).length;
    final salesCents = paid.fold<int>(0, (s, o) => s + o.totalCents);

    final tables = floor.tables;
    final occupied = tables.where((t) => t.occupied).length;

    final kitchenQueue = orders
        .where((o) => !o.isCancelled && !o.isPaid)
        .length;

    final modules = adminModules()
        .where((m) => !m.addOn || m.id == 'rider')
        .toList();
    final activeCount = modules.where((m) => !m.addOn).length;
    final dockModules = modules.where((m) => m.dock && !m.addOn).toList();

    final hour = today.hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 17
        ? 'Good afternoon'
        : 'Good evening';
    final name = session.name ?? 'Admin';
    final restaurant = _restaurant;
    final clock = DateFormat('EEE d MMM HH:mm').format(today);
    final hostOnline = sync.link == LinkState.online;

    final wide = MediaQuery.sizeOf(context).width >= 1100;
    final columns = wide
        ? TsSize.launcherColumns
        : TsSize.launcherColumnsCompact;

    return SizedBox.expand(
      child: TillWallpaper(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TillMenuBar(
              restaurantName: restaurant,
              leftExtra: Text(
                'Shift open',
                style: TsText.label.copyWith(color: TsColors.glassText2),
              ),
              trailing: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: hostOnline
                            ? const Color(0xFF7ED3B2)
                            : TsColors.danger,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      hostOnline ? 'Host online' : 'Host offline',
                      style: TsText.label.copyWith(color: TsColors.glassText2),
                    ),
                  ],
                ),
                Text(
                  name,
                  style: TsText.label.copyWith(color: TsColors.glassText2),
                ),
                Text(
                  clock,
                  style: TsText.label.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              isMaximised: _isFullScreen,
              onMinimise: () async {
                if (kIsWeb || !Platform.isWindows) return;
                try {
                  if (await windowManager.isFullScreen()) {
                    await windowManager.setFullScreen(false);
                    if (mounted) setState(() => _isFullScreen = false);
                  }
                  await windowManager.minimize();
                } catch (_) {}
              },
              onMaximise: () async {
                if (kIsWeb || !Platform.isWindows) return;
                try {
                  final full = await windowManager.isFullScreen();
                  await windowManager.setFullScreen(!full);
                  if (mounted) setState(() => _isFullScreen = !full);
                } catch (_) {}
              },
              onExit: () async {
                if (!kIsWeb && Platform.isWindows) {
                  try {
                    await windowManager.close();
                    return;
                  } catch (_) {}
                }
                exit(0);
              },
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  wide ? 56 : 28,
                  48,
                  wide ? 56 : 28,
                  TsSize.dockBottom + TsSize.dockTile + 28,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('$greeting, $name', style: TsText.display),
                          const SizedBox(height: 6),
                          Text(
                            '$activeCount modules active on this license · open an app to get started',
                            style: TsText.body.copyWith(
                              fontSize: 15,
                              color: TsColors.glassText2,
                            ),
                          ),
                          const SizedBox(height: 20),
                          Expanded(
                            child: GridView.builder(
                              itemCount: modules.length,
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: columns,
                                    // Tile is ~110 tall; keep cells short so rows sit closer.
                                    mainAxisSpacing: TsSpace.s16,
                                    crossAxisSpacing: 8,
                                    childAspectRatio: 1.15,
                                  ),
                              itemBuilder: (context, i) {
                                final m = modules[i];
                                return Center(
                                  child: AppTile(
                                    label: m.addOn
                                        ? '${m.label} · add on'
                                        : m.label,
                                    icon: m.icon,
                                    color: m.color,
                                    iconColor: m.iconColor,
                                    addOn: m.addOn,
                                    onTap: m.addOn
                                        ? null
                                        : () => widget.onOpenModule(m.id),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 20),
                    SizedBox(
                      width: 300,
                      child: _WidgetsColumn(
                        salesLabel: Money.format(salesCents, currency),
                        salesSub: '${paid.length} orders · $open open',
                        tablesLabel: '$occupied / ${tables.length}',
                        kitchenLabel: '$kitchenQueue',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: TsSize.dockBottom),
                child: TillDock(
                  items: [
                    for (final m in dockModules)
                      TillDockItem(
                        icon: m.icon,
                        color: m.color,
                        iconColor: m.iconColor,
                        tooltip: m.label,
                        onTap: () => widget.onOpenModule(m.id),
                      ),
                  ],
                  onLock: widget.onLock,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WidgetsColumn extends StatelessWidget {
  const _WidgetsColumn({
    required this.salesLabel,
    required this.salesSub,
    required this.tablesLabel,
    required this.kitchenLabel,
  });

  final String salesLabel;
  final String salesSub;
  final String tablesLabel;
  final String kitchenLabel;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        GlassPanel(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Today's sales",
                style: TsText.label.copyWith(color: TsColors.glassText2),
              ),
              const SizedBox(height: 6),
              Text(
                salesLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TsText.h1Kpi.copyWith(color: Colors.white, fontSize: 30),
              ),
              const SizedBox(height: 4),
              Text(
                salesSub,
                style: TsText.caption.copyWith(color: const Color(0xFF7ED3B2)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: GlassPanel(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tables',
                      style: TsText.label.copyWith(color: TsColors.glassText2),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tablesLabel,
                      style: TsText.h2.copyWith(
                        color: Colors.white,
                        fontSize: 24,
                      ),
                    ),
                    Text(
                      'occupied',
                      style: TsText.caption.copyWith(
                        color: TsColors.glassText2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: GlassPanel(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Kitchen',
                      style: TsText.label.copyWith(color: TsColors.glassText2),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      kitchenLabel,
                      style: TsText.h2.copyWith(
                        color: Colors.white,
                        fontSize: 24,
                      ),
                    ),
                    Text(
                      'in queue',
                      style: TsText.caption.copyWith(
                        color: TsColors.glassText2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        GlassPanel(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Notifications',
                style: TsText.label.copyWith(color: TsColors.glassText2),
              ),
              const SizedBox(height: 12),
              _Notif(
                color: TsColors.accent,
                title: kitchenLabel == '0'
                    ? 'Kitchen is clear'
                    : '$kitchenLabel open orders in kitchen',
                sub: 'Live from orders',
              ),
              const SizedBox(height: 12),
              const _Notif(
                color: Color(0xFF5B8DEF),
                title: 'Host connection',
                sub: 'See menu bar status',
              ),
              const SizedBox(height: 12),
              const _Notif(
                color: Color(0xFFE58AA8),
                title: 'Backups run on the host',
                sub: 'Every 15 minutes',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Notif extends StatelessWidget {
  const _Notif({required this.color, required this.title, required this.sub});

  final Color color;
  final String title;
  final String sub;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 5),
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TsText.body.copyWith(color: Colors.white)),
              Text(
                sub,
                style: TsText.caption.copyWith(color: const Color(0xA6FFFFFF)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
