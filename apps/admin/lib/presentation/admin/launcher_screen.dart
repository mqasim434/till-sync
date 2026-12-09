import 'dart:async';
import 'dart:io' show exit, Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:window_manager/window_manager.dart';

import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';
import '../../windows_window.dart';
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

class _LauncherScreenState extends ConsumerState<LauncherScreen>
    with WindowListener {
  String _restaurant = 'TillSync';
  bool _isMaximised = true;
  Order? _toastOrder;
  Timer? _toastTimer;
  final _notifKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (!kIsWeb && Platform.isWindows) {
      windowManager.addListener(this);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadRestaurant();
      _syncMaximisedFlag();
    });
  }

  @override
  void dispose() {
    if (!kIsWeb && Platform.isWindows) {
      windowManager.removeListener(this);
    }
    _toastTimer?.cancel();
    super.dispose();
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => _isMaximised = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _isMaximised = false);
  }

  @override
  void onWindowRestore() {
    unawaited(_syncMaximisedFlag());
  }

  @override
  void onWindowEnterFullScreen() {
    if (mounted) setState(() => _isMaximised = true);
  }

  @override
  void onWindowLeaveFullScreen() {
    unawaited(_syncMaximisedFlag());
  }

  void _showOrderToast(Order order) {
    _toastTimer?.cancel();
    setState(() => _toastOrder = order);
    _toastTimer = Timer(const Duration(seconds: 8), () {
      if (mounted) setState(() => _toastOrder = null);
    });
  }

  void _openOrdersFromAlert(Order order) {
    ref.read(incomingOrderAlertsProvider.notifier).dismiss(order.id);
    setState(() => _toastOrder = null);
    widget.onOpenModule('orders');
  }

  Future<void> _showNotificationsMenu() async {
    final alerts = ref.read(incomingOrderAlertsProvider);
    final box = _notifKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final offset = box.localToGlobal(Offset.zero, ancestor: overlay);
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        offset.dx,
        offset.dy + box.size.height + 6,
        overlay.size.width - offset.dx - box.size.width,
        0,
      ),
      items: [
        if (alerts.unread.isEmpty)
          const PopupMenuItem<String>(
            enabled: false,
            value: 'empty',
            child: Text('No new waiter orders'),
          )
        else ...[
          for (final order in alerts.unread.take(8))
            PopupMenuItem<String>(
              value: order.id,
              child: SizedBox(
                width: 260,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.displayId,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      [
                        order.orderType.label,
                        if (order.tableNumber?.isNotEmpty == true) order.tableNumber!,
                        if (order.placedByName?.isNotEmpty == true) order.placedByName!,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Color(0xFF6A665C)),
                    ),
                  ],
                ),
              ),
            ),
          const PopupMenuDivider(),
          const PopupMenuItem<String>(
            value: 'clear',
            child: Text('Clear all'),
          ),
        ],
      ],
    );
    if (!mounted || selected == null) return;
    if (selected == 'clear') {
      ref.read(incomingOrderAlertsProvider.notifier).clear();
      setState(() => _toastOrder = null);
      return;
    }
    if (selected == 'empty') return;
    Order? match;
    for (final o in alerts.unread) {
      if (o.id == selected) {
        match = o;
        break;
      }
    }
    if (match != null) {
      _openOrdersFromAlert(match);
    } else {
      widget.onOpenModule('orders');
    }
  }

  Future<void> _syncMaximisedFlag() async {
    if (kIsWeb || !Platform.isWindows) return;
    try {
      final filled = await isAdminWindowFilled();
      if (mounted) setState(() => _isMaximised = filled);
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
    ref.listen<IncomingOrderAlertsState>(incomingOrderAlertsProvider, (prev, next) {
      if (next.epoch == (prev?.epoch ?? 0)) return;
      final order = next.latest;
      if (order == null) return;
      _showOrderToast(order);
    });

    final session = ref.watch(sessionProvider);
    final alerts = ref.watch(incomingOrderAlertsProvider);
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

    final kitchenQueue = todays.where((o) => !o.isCancelled && !o.isPaid).length;

    final license = ref.watch(licenseProvider);
    final modulesState = ref.watch(modulesProvider);
    bool licensed(String id) {
      if (id == 'core') return true;
      if (modulesState.isNotEmpty) {
        return ref.read(modulesProvider.notifier).isActive(id);
      }
      return license.modules.contains(id);
    }

    final modules = visibleLauncherModules(
      isLicensed: licensed,
      userAllowedModules: session.allowedModules,
      isAdmin: session.role == UserRole.admin,
    );
    final activeCount = modules.where((m) => !m.addOn).length;
    final dockModules = modules.where((m) => m.dock && !m.addOn).toList();
    final trialExpired = license.state == LicenseLifecycle.trialExpired;
    final banner = switch (license.state) {
      LicenseLifecycle.unlicensed => (
          'Not activated',
          'Import a license in Settings to unlock purchased modules.',
        ),
      LicenseLifecycle.supportExpired => (
          'Support expired',
          'The host keeps working — renew support when you can.',
        ),
      LicenseLifecycle.trialExpired => (
          'Trial expired',
          'Order booth is locked until you activate a paid license.',
        ),
      LicenseLifecycle.active => null,
    };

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
    final fillDesktop = _isMaximised;
    final columns = fillDesktop
        ? TsSize.launcherColumnsMax
        : wide
            ? TsSize.launcherColumns
            : TsSize.launcherColumnsCompact;
    final tileSize =
        fillDesktop ? TsSize.launcherTileMax : TsSize.launcherTile;
    final iconSize =
        fillDesktop ? TsSize.launcherIconMax : TsSize.launcherIcon;
    final hPad = fillDesktop ? 72.0 : (wide ? 56.0 : 28.0);
    final topPad = fillDesktop ? 56.0 : 48.0;
    final dockClearance = TsSize.dockBottom + TsSize.dockTile + (fillDesktop ? 40 : 28);

    return SizedBox.expand(
      child: TillWallpaper(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TillMenuBar(
              restaurantName: restaurant,
              leftExtra: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Shift open',
                    style: TsText.label.copyWith(color: TsColors.glassText2),
                  ),
                  if (banner != null) ...[
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: trialExpired
                            ? TsColors.danger.withValues(alpha: 0.25)
                            : const Color(0x33F2A541),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: trialExpired ? TsColors.danger : const Color(0x88F2A541),
                        ),
                      ),
                      child: Text(
                        banner.$1,
                        style: TsText.label.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              trailing: [
                KeyedSubtree(
                  key: _notifKey,
                  child: _NotificationBell(
                    count: alerts.count,
                    onPressed: _showNotificationsMenu,
                  ),
                ),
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
              isMaximised: _isMaximised,
              onMinimise: () async {
                if (kIsWeb || !Platform.isWindows) return;
                try {
                  await minimizeAdminWindow();
                } catch (_) {}
              },
              onMaximise: () async {
                if (kIsWeb || !Platform.isWindows) return;
                try {
                  if (_isMaximised) {
                    await restoreAdminWindow();
                    if (mounted) setState(() => _isMaximised = false);
                  } else {
                    await maximizeAdminWindow();
                    if (mounted) setState(() => _isMaximised = true);
                  }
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
                  hPad,
                  topPad,
                  hPad,
                  dockClearance,
                ),
                child: Row(
                  crossAxisAlignment: fillDesktop
                      ? CrossAxisAlignment.stretch
                      : CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$greeting, $name',
                            style: fillDesktop
                                ? TsText.display.copyWith(fontSize: 40)
                                : TsText.display,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            banner?.$2 ??
                                '$activeCount modules active on this license · open an app to get started',
                            style: TsText.body.copyWith(
                              fontSize: 15,
                              color: TsColors.glassText2,
                            ),
                          ),
                          SizedBox(height: fillDesktop ? 28 : 20),
                          Expanded(
                            child: GridView.builder(
                              itemCount: modules.length,
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: columns,
                                    mainAxisSpacing:
                                        fillDesktop ? TsSpace.s24 : TsSpace.s16,
                                    crossAxisSpacing: fillDesktop ? 14 : 8,
                                    // Explicit height: icon tile + gap + label
                                    // (+ hover lift), so cells never clip.
                                    mainAxisExtent: tileSize + TsSpace.s10 + 26,
                                  ),
                              itemBuilder: (context, i) {
                                final m = modules[i];
                                final boothLocked = trialExpired && m.id == 'booth';
                                return Align(
                                  alignment: fillDesktop
                                      ? Alignment.center
                                      : Alignment.topCenter,
                                  child: AppTile(
                                    label: m.addOn
                                        ? '${m.label} · add on'
                                        : boothLocked
                                            ? '${m.label} · locked'
                                            : m.label,
                                    icon: m.icon,
                                    color: m.color,
                                    iconColor: m.iconColor,
                                    tileSize: tileSize,
                                    iconSize: iconSize,
                                    addOn: m.addOn || boothLocked,
                                    onTap: boothLocked
                                        ? () => widget.onOpenModule('settings')
                                        : m.addOn
                                            ? () {
                                                ref
                                                    .read(settingsSearchSeedProvider.notifier)
                                                    .state = 'license';
                                                widget.onOpenModule('settings');
                                              }
                                            : () => widget.onOpenModule(m.id),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: fillDesktop ? 28 : 20),
                    SizedBox(
                      width: fillDesktop ? 340 : 300,
                      child: _WidgetsColumn(
                        fillHeight: fillDesktop,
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
                padding: EdgeInsets.only(
                  bottom: fillDesktop ? TsSize.dockBottom + 8 : TsSize.dockBottom,
                ),
                child: TillDock(
                  items: [
                    for (final m in dockModules)
                      TillDockItem(
                        icon: m.icon,
                        color: m.color,
                        iconColor: m.iconColor,
                        tooltip: trialExpired && m.id == 'booth'
                            ? '${m.label} (locked)'
                            : m.label,
                        onTap: () {
                          if (trialExpired && m.id == 'booth') {
                            ref.read(settingsSearchSeedProvider.notifier).state =
                                'license';
                            widget.onOpenModule('settings');
                            return;
                          }
                          widget.onOpenModule(m.id);
                        },
                      ),
                  ],
                  onLock: widget.onLock,
                ),
              ),
            ),
          ],
        ),
            if (_toastOrder != null)
              Positioned(
                top: TsSize.menuBarHeight + 16,
                right: wide ? 56 : 28,
                child: _IncomingOrderToast(
                  order: _toastOrder!,
                  onOpen: () => _openOrdersFromAlert(_toastOrder!),
                  onDismiss: () {
                    final id = _toastOrder?.id;
                    setState(() => _toastOrder = null);
                    if (id != null) {
                      ref.read(incomingOrderAlertsProvider.notifier).dismiss(id);
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NotificationBell extends StatelessWidget {
  const _NotificationBell({required this.count, required this.onPressed});

  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        IconButton(
          tooltip: count == 0 ? 'Notifications' : '$count new order${count == 1 ? '' : 's'}',
          onPressed: onPressed,
          style: IconButton.styleFrom(
            minimumSize: const Size(36, 36),
            fixedSize: const Size(36, 36),
            foregroundColor: Colors.white,
            padding: EdgeInsets.zero,
          ),
          icon: Icon(
            count > 0 ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
            size: 20,
          ),
        ),
        if (count > 0)
          Positioned(
            top: 4,
            right: 4,
            child: Container(
              constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: TsColors.accent,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: Text(
                count > 9 ? '9+' : '$count',
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: TsColors.onAccent,
                  height: 1,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _IncomingOrderToast extends StatelessWidget {
  const _IncomingOrderToast({
    required this.order,
    required this.onOpen,
    required this.onDismiss,
  });

  final Order order;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final who = order.placedByName?.trim().isNotEmpty == true
        ? order.placedByName!.trim()
        : 'Waiter';
    final where = order.tableNumber?.trim().isNotEmpty == true
        ? order.tableNumber!.trim()
        : order.orderType.label;

    return Material(
      color: Colors.transparent,
      child: Container(
        width: 340,
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        decoration: BoxDecoration(
          color: TsColors.surfaceRaised,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: TsColors.selectedBorder, width: 1.5),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: TsColors.accent.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.restaurant_menu, color: TsColors.accent, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'New order · ${order.displayId}',
                    style: TsText.bodyStrong.copyWith(color: TsColors.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$who · $where',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TsText.caption.copyWith(color: TsColors.textMuted),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      TextButton(
                        onPressed: onOpen,
                        style: TextButton.styleFrom(
                          foregroundColor: TsColors.accent,
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text(
                          'Open Orders',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton(
                        onPressed: onDismiss,
                        style: TextButton.styleFrom(
                          foregroundColor: TsColors.textMuted,
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('Dismiss'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: onDismiss,
              tooltip: 'Dismiss',
              style: IconButton.styleFrom(
                minimumSize: const Size(32, 32),
                fixedSize: const Size(32, 32),
                foregroundColor: TsColors.textMuted,
              ),
              icon: const Icon(Icons.close, size: 18),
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
    this.fillHeight = false,
  });

  final String salesLabel;
  final String salesSub;
  final String tablesLabel;
  final String kitchenLabel;
  final bool fillHeight;

  @override
  Widget build(BuildContext context) {
    final notifications = GlassPanel(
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
          if (fillHeight) const Spacer(),
        ],
      ),
    );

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
                style: TsText.h1Kpi.copyWith(
                  color: Colors.white,
                  fontSize: fillHeight ? 36 : 30,
                ),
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
                        fontSize: fillHeight ? 28 : 24,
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
                        fontSize: fillHeight ? 28 : 24,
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
        if (fillHeight) Expanded(child: notifications) else notifications,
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