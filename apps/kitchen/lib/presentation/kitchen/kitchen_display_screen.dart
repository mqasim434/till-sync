import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

class KitchenDisplayScreen extends ConsumerStatefulWidget {
  const KitchenDisplayScreen({super.key});

  @override
  ConsumerState<KitchenDisplayScreen> createState() =>
      _KitchenDisplayScreenState();
}

class _KitchenDisplayScreenState extends ConsumerState<KitchenDisplayScreen> {
  List<Order> _tickets = const [];
  List<String> _stations = const [];
  String? _station;
  String _restaurant = 'TillSync';
  int _alertMinutes = 10;
  bool _loading = true;
  String? _error;
  Set<String> _knownIds = {};
  final _chime = OrderAlertPlayer();
  Timer? _clock;
  Timer? _refreshDebounce;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  @override
  void dispose() {
    _clock?.cancel();
    _refreshDebounce?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    unawaited(_chime.dispose());
    super.dispose();
  }

  /// Coalesce rapid local order-stream ticks into one HTTP refresh.
  void _scheduleTicketRefresh() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 450), () {
      unawaited(_refreshTickets());
    });
  }

  Future<void> _bootstrap() async {
    final session = ref.read(sessionProvider);
    final host = session.hostBaseUrl;
    if (host == null) return;
    final api = ref.read(apiClientProvider)..setBaseUrl(host);
    if (session.userId != null && session.role != null) {
      api.setAuth(userId: session.userId!, role: session.role!.name);
    }
    try {
      final settings = await api.fetchSettings();
      if (mounted) {
        setState(() {
          _restaurant = settings.restaurantName;
          _alertMinutes = settings.kitchenAlertMinutes;
        });
      }
    } catch (_) {}
    try {
      final stations = await api.fetchKitchenStations();
      if (mounted) setState(() => _stations = stations);
    } catch (_) {}
    await _refreshTickets(initial: true);
  }

  Future<void> _refreshTickets({bool initial = false}) async {
    try {
      final api = ref.read(apiClientProvider);
      final tickets = await api.fetchKitchenTickets(station: _station);
      if (!mounted) return;
      final ids = tickets.map((t) => t.id).toSet();
      if (!initial) {
        final newcomers = ids.difference(_knownIds).where((id) {
          final t = tickets.where((o) => o.id == id);
          return t.isNotEmpty && t.first.kitchenStatus == KitchenStatus.queued;
        });
        if (newcomers.isNotEmpty) unawaited(_chime.playTicketChime());
      }
      setState(() {
        _tickets = tickets;
        _knownIds = ids;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _patch(Order order, KitchenStatus next) async {
    try {
      await ref.read(apiClientProvider).patchKitchenTicket(order.id, next);
      await _refreshTickets();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update: $e')),
      );
    }
  }

  Future<void> _confirmSignOut() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave kitchen display?'),
        content: const Text('You will need a kitchen PIN to return.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (ok == true && mounted) {
      ref.read(sessionProvider.notifier).logout();
    }
  }

  List<Order> _col(KitchenStatus s) =>
      _tickets.where((t) => t.kitchenStatus == s).toList();

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(connectionStatusProvider);
    ref.listen(connectionStatusProvider, (prev, next) {
      if (prev?.link != LinkState.online && next.link == LinkState.online) {
        unawaited(_refreshTickets());
      }
    });
    // Refetch when local orders stream updates (WS upserts) — debounced.
    ref.listen(ordersProvider, (prev, next) {
      _scheduleTicketRefresh();
    });

    final offline = sync.link != LinkState.online;
    final clock = DateFormat('HH:mm').format(_now);

    return Scaffold(
      backgroundColor: TsColors.kdsBg,
      body: Column(
        children: [
          _Header(
            restaurant: _restaurant,
            station: _station,
            stations: _stations,
            clock: clock,
            onStation: (s) {
              setState(() => _station = s);
              unawaited(_refreshTickets());
            },
            onSignOut: _confirmSignOut,
          ),
          if (offline)
            Container(
              width: double.infinity,
              color: TsColors.danger.withValues(alpha: 0.85),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: const Text(
                'Host unreachable — showing last tickets',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          Expanded(
            child: _loading && _tickets.isEmpty
                ? const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  )
                : Padding(
                    padding: EdgeInsets.fromLTRB(
                      isPhoneLayout(context) ? 12 : 24,
                      isPhoneLayout(context) ? 12 : 18,
                      isPhoneLayout(context) ? 12 : 24,
                      12,
                    ),
                    child: _KitchenBoard(
                      newTickets: _col(KitchenStatus.queued),
                      preparingTickets: _col(KitchenStatus.preparing),
                      readyTickets: _col(KitchenStatus.ready),
                      alertMinutes: _alertMinutes,
                      now: _now,
                      onStart: (o) => _patch(o, KitchenStatus.preparing),
                      onReady: (o) => _patch(o, KitchenStatus.ready),
                      onBump: (o) => _patch(o, KitchenStatus.served),
                    ),
                  ),
          ),
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.1))),
            ),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    'Red header means over $_alertMinutes minutes',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      color: Colors.white.withValues(alpha: 0.75),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    offline ? 'Reconnecting…' : 'Connected to counter PC over LAN',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      color: Colors.white.withValues(alpha: 0.75),
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _error!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Color(0xFFFFB4A8)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _KitchenBoard extends StatelessWidget {
  const _KitchenBoard({
    required this.newTickets,
    required this.preparingTickets,
    required this.readyTickets,
    required this.alertMinutes,
    required this.now,
    required this.onStart,
    required this.onReady,
    required this.onBump,
  });

  final List<Order> newTickets;
  final List<Order> preparingTickets;
  final List<Order> readyTickets;
  final int alertMinutes;
  final DateTime now;
  final ValueChanged<Order> onStart;
  final ValueChanged<Order> onReady;
  final ValueChanged<Order> onBump;

  @override
  Widget build(BuildContext context) {
    final columns = [
      _Column(
        title: 'New',
        tickets: newTickets,
        alertMinutes: alertMinutes,
        now: now,
        onAction: onStart,
        actionLabel: 'Start cooking',
        accent: const Color(0xFF2B4C7E),
      ),
      _Column(
        title: 'Preparing',
        tickets: preparingTickets,
        alertMinutes: alertMinutes,
        now: now,
        onAction: onReady,
        actionLabel: 'Mark ready',
        accent: const Color(0xFF7A4A12),
        overdueAccent: const Color(0xFF8A2A1A),
      ),
      _Column(
        title: 'Ready',
        tickets: readyTickets,
        alertMinutes: alertMinutes,
        now: now,
        onAction: onBump,
        actionLabel: 'Bump, picked up',
        accent: const Color(0xFF1E5A3E),
        darkAction: true,
      ),
    ];

    if (isKitchenBoardWide(context)) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < columns.length; i++) ...[
            if (i > 0) const SizedBox(width: 18),
            Expanded(child: columns[i]),
          ],
        ],
      );
    }

    // Phone / narrow Windows: swipeable columns with tab labels.
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white54,
            indicatorColor: TsColors.accent,
            tabs: [
              Tab(text: 'New (${newTickets.length})'),
              Tab(text: 'Cooking (${preparingTickets.length})'),
              Tab(text: 'Ready (${readyTickets.length})'),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: TabBarView(children: columns),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.restaurant,
    required this.station,
    required this.stations,
    required this.clock,
    required this.onStation,
    required this.onSignOut,
  });

  final String restaurant;
  final String? station;
  final List<String> stations;
  final String clock;
  final ValueChanged<String?> onStation;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final compact = isPhoneLayout(context);
    return Container(
      constraints: BoxConstraints(minHeight: compact ? 56 : 64),
      padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 24, vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.1))),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: TsModules.kitchen,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.local_fire_department, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  compact ? 'Kitchen' : 'Kitchen display',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'SpaceGrotesk',
                    fontSize: compact ? 18 : 20,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                Text(
                  '$restaurant · ${station ?? 'All stations'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    color: Colors.white.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(
                children: [
                  _StationChip(label: 'All', selected: station == null, onTap: () => onStation(null)),
                  for (final s in stations) ...[
                    const SizedBox(width: 8),
                    _StationChip(label: s, selected: station == s, onTap: () => onStation(s)),
                  ],
                  const SizedBox(width: 12),
                  Text(
                    clock,
                    style: TextStyle(
                      fontFamily: 'SpaceGrotesk',
                      fontSize: compact ? 18 : 22,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Sign out',
            onPressed: onSignOut,
            icon: Icon(
              Icons.logout_rounded,
              color: Colors.white.withValues(alpha: 0.85),
            ),
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          ),
        ],
      ),
    );
  }
}

class _StationChip extends StatelessWidget {
  const _StationChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? Colors.white : Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? Colors.white : Colors.white.withValues(alpha: 0.3),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: selected ? TsColors.textPrimary : Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _Column extends StatelessWidget {
  const _Column({
    required this.title,
    required this.tickets,
    required this.alertMinutes,
    required this.now,
    required this.onAction,
    required this.actionLabel,
    required this.accent,
    this.overdueAccent,
    this.darkAction = false,
  });

  final String title;
  final List<Order> tickets;
  final int alertMinutes;
  final DateTime now;
  final ValueChanged<Order> onAction;
  final String actionLabel;
  final Color accent;
  final Color? overdueAccent;
  final bool darkAction;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              title,
              style: const TextStyle(
                fontFamily: 'SpaceGrotesk',
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${tickets.length}',
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView.separated(
            itemCount: tickets.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, i) {
              final o = tickets[i];
              final age = now.difference(DateTime.tryParse(o.createdAt)?.toLocal() ?? now);
              final overdue = age.inMinutes >= alertMinutes;
              final header = overdue && overdueAccent != null ? overdueAccent! : accent;
              return _TicketCard(
                order: o,
                headerColor: header,
                age: age,
                actionLabel: actionLabel,
                darkAction: darkAction,
                onAction: () => onAction(o),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TicketCard extends StatelessWidget {
  const _TicketCard({
    required this.order,
    required this.headerColor,
    required this.age,
    required this.actionLabel,
    required this.darkAction,
    required this.onAction,
  });

  final Order order;
  final Color headerColor;
  final Duration age;
  final String actionLabel;
  final bool darkAction;
  final VoidCallback onAction;

  String get _meta {
    final parts = <String>[];
    if (order.tableNumber != null && order.tableNumber!.isNotEmpty) {
      parts.add('Table ${order.tableNumber}');
    }
    parts.add(order.orderType.label);
    if (order.placedByName != null && order.placedByName!.isNotEmpty) {
      parts.add(order.placedByName!);
    }
    return parts.join(' · ');
  }

  String get _timer {
    final m = age.inMinutes;
    final s = age.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: const Color(0xFFFBFAF7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: headerColor,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Text(
                    order.displayId,
                    style: const TextStyle(
                      fontFamily: 'SpaceGrotesk',
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    _timer,
                    style: const TextStyle(
                      fontFamily: 'SpaceGrotesk',
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _meta,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      color: Color(0xFF55524A),
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final item in order.items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '${item.qty} ${item.productName ?? 'Item'}${item.variantName != null && item.variantName!.isNotEmpty ? ' ${item.variantName}' : ''}',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1F1F1C),
                        ),
                      ),
                    ),
                  if (order.note != null && order.note!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFBE7CC),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        order.note!,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          color: Color(0xFF7A4300),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 46,
                    child: FilledButton(
                      onPressed: onAction,
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            darkAction ? const Color(0xFF1F1F1C) : const Color(0xFFF2A541),
                        foregroundColor:
                            darkAction ? Colors.white : const Color(0xFF2A1A00),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        actionLabel,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
