import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

enum _DayTab { today, yesterday, pickDate }

enum _StatusFilter { all, open, unpaid, paid, cancelled }

class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key, this.query = ''});

  final String query;

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  late DateTime _day;
  _DayTab _dayTab = _DayTab.today;
  _StatusFilter _statusFilter = _StatusFilter.all;
  final _expanded = <String>{};
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _day = DateTime(now.year, now.month, now.day);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshFromHost());
  }

  Future<void> _setDayTab(_DayTab tab) async {
    if (tab == _DayTab.pickDate) {
      await _pickCustom();
      return;
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    setState(() {
      _dayTab = tab;
      _day = tab == _DayTab.today ? today : today.subtract(const Duration(days: 1));
    });
    await _refreshFromHost();
  }

  Future<void> _pickCustom() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() {
        _day = DateTime(picked.year, picked.month, picked.day);
        _dayTab = _DayTab.pickDate;
      });
      await _refreshFromHost();
    }
  }

  Future<void> _refreshFromHost() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      final ymd =
          '${_day.year.toString().padLeft(4, '0')}-${_day.month.toString().padLeft(2, '0')}-${_day.day.toString().padLeft(2, '0')}';
      final orders = await ref.read(apiClientProvider).fetchOrders(date: ymd);
      for (final order in orders) {
        await ref.read(localDbProvider).upsertOrderFromHost(order);
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _cancel(Order order) async {
    try {
      final session = ref.read(sessionProvider);
      final api = ref.read(apiClientProvider);
      final host = session.hostBaseUrl;
      if (host != null) api.setBaseUrl(host);
      final userId = session.userId;
      final role = session.role;
      if (userId != null && role != null) {
        api.setAuth(userId: userId, role: role.name);
      }
      final updated = await api.cancelOrder(order.id);
      await ref.read(localDbProvider).markOrderCancelled(updated);
    } catch (e) {
      if (!mounted) return;
      final msg = e is DioException ? messageFromDio(e) : '$e';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Cancel failed: $msg')));
    }
  }

  bool _matchesStatus(Order o, _StatusFilter f) {
    switch (f) {
      case _StatusFilter.all:
        return true;
      case _StatusFilter.open:
        return !o.isCancelled && !o.isPaid && !o.isBillPrinted;
      case _StatusFilter.unpaid:
        return !o.isCancelled && !o.isPaid && o.isBillPrinted;
      case _StatusFilter.paid:
        return !o.isCancelled && o.isPaid;
      case _StatusFilter.cancelled:
        return o.isCancelled;
    }
  }

  StatusBadgeKind _badgeKind(Order o) {
    return StatusBadge.fromOrderFlags(
          cancelled: o.isCancelled,
          paid: o.isPaid,
          billPrinted: o.isBillPrinted,
        ) ??
        StatusBadgeKind.open;
  }

  String _partyLabel(Order o) {
    if (o.orderType == OrderType.dineIn) {
      final table = o.tableNumber?.trim();
      if (table != null && table.isNotEmpty) return table;
      return '—';
    }
    final note = o.note?.trim();
    if (note != null && note.isNotEmpty) return note;
    return 'Walk-in';
  }

  String _placedByLine(Order o) {
    final name = o.placedByName?.trim();
    final who = (name != null && name.isNotEmpty) ? name : 'Staff';
    return 'Placed by $who';
  }

  Future<void> _setKitchen(Order order, KitchenStatus status) async {
    try {
      final updated = await ref.read(apiClientProvider).patchKitchenTicket(order.id, status);
      await ref.read(localDbProvider).upsertOrderFromHost(updated);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Kitchen update failed: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(ordersProvider).maybeWhen(data: (v) => v, orElse: () => <Order>[]);
    final currency = ref.watch(currencyProvider);
    ref.watch(modulesProvider);
    ref.watch(licenseProvider);
    final kitchenOn = ref.read(modulesProvider.notifier).isActive('kitchen');
    final q = widget.query.toLowerCase();

    final dayRows = all.where((o) {
      final created = DateTime.tryParse(o.createdAt)?.toLocal();
      if (created == null) return false;
      final sameDay = created.year == _day.year && created.month == _day.month && created.day == _day.day;
      if (!sameDay) return false;
      if (q.isEmpty) return true;
      return o.displayId.toLowerCase().contains(q) ||
          o.id.toLowerCase().contains(q) ||
          (o.tableNumber ?? '').toLowerCase().contains(q) ||
          (o.note ?? '').toLowerCase().contains(q) ||
          (o.placedByName ?? '').toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final counts = {
      _StatusFilter.all: dayRows.length,
      _StatusFilter.open: dayRows.where((o) => _matchesStatus(o, _StatusFilter.open)).length,
      _StatusFilter.unpaid: dayRows.where((o) => _matchesStatus(o, _StatusFilter.unpaid)).length,
      _StatusFilter.paid: dayRows.where((o) => _matchesStatus(o, _StatusFilter.paid)).length,
      _StatusFilter.cancelled: dayRows.where((o) => _matchesStatus(o, _StatusFilter.cancelled)).length,
    };

    final rows = dayRows.where((o) => _matchesStatus(o, _statusFilter)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Orders',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(width: 12),
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.successBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 7, color: AppColors.success),
                    SizedBox(width: 6),
                    Text(
                      'Live',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.successText,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Flexible(
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SegmentedTabs<_DayTab>(
                      values: const [_DayTab.today, _DayTab.yesterday, _DayTab.pickDate],
                      labels: const ['Today', 'Yesterday', 'Pick date'],
                      selected: _dayTab,
                      onChanged: _setDayTab,
                    ),
                    OutlinedButton(
                      onPressed: _refreshing ? null : _refreshFromHost,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        side: const BorderSide(color: AppColors.borderStrong),
                        foregroundColor: AppColors.text,
                        backgroundColor: AppColors.surface,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: _refreshing
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text(
                              'Refresh',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: _StatusTabs(
            selected: _statusFilter,
            counts: counts,
            onChanged: (f) => setState(() => _statusFilter = f),
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: rows.isEmpty
                    ? const Center(
                        child: Text(
                          'No orders for this date',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            color: AppColors.textSubtle,
                            fontSize: 14,
                          ),
                        ),
                      )
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          return SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SizedBox(
                              width: constraints.maxWidth < 760 ? 760 : constraints.maxWidth,
                              child: Column(
                                children: [
                                  const _TableHeader(),
                                  Expanded(
                                    child: ListView.builder(
                                      itemCount: rows.length,
                                      itemBuilder: (context, i) {
                                        final order = rows[i];
                                        return _OrderRow(
                                          order: order,
                                          currency: currency,
                                          expanded: _expanded.contains(order.id),
                                          partyLabel: _partyLabel(order),
                                          placedByLine: _placedByLine(order),
                                          badgeKind: _badgeKind(order),
                                          kitchenBadge: kitchenOn && !order.isCancelled
                                              ? StatusBadge.fromKitchenStatus(order.kitchenStatus)
                                              : null,
                                          onKitchenStatus: kitchenOn && !order.isCancelled
                                              ? (s) => _setKitchen(order, s)
                                              : null,
                                          onToggle: () => setState(() {
                                            if (_expanded.contains(order.id)) {
                                              _expanded.remove(order.id);
                                            } else {
                                              _expanded.add(order.id);
                                            }
                                          }),
                                          onCancel: order.isCancelled ? null : () => _cancel(order),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusTabs extends StatelessWidget {
  const _StatusTabs({
    required this.selected,
    required this.counts,
    required this.onChanged,
  });

  final _StatusFilter selected;
  final Map<_StatusFilter, int> counts;
  final ValueChanged<_StatusFilter> onChanged;

  static const _items = [
    (_StatusFilter.all, 'All'),
    (_StatusFilter.open, 'Open'),
    (_StatusFilter.unpaid, 'Unpaid'),
    (_StatusFilter.paid, 'Paid'),
    (_StatusFilter.cancelled, 'Cancelled'),
  ];

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (filter, label) in _items)
              _StatusTab(
                label: label,
                count: counts[filter] ?? 0,
                selected: selected == filter,
                onTap: () => onChanged(filter),
              ),
          ],
        ),
      ),
    );
  }
}

class _StatusTab extends StatelessWidget {
  const _StatusTab({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? AppColors.primary : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        alignment: Alignment.center,
        child: Text.rich(
          TextSpan(
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 14,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? AppColors.text : AppColors.textMuted,
            ),
            children: [
              TextSpan(text: label),
              TextSpan(
                text: ' $count',
                style: TextStyle(
                  color: selected ? AppColors.textSubtle : AppColors.textMuted,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TableHeader extends StatelessWidget {
  const _TableHeader();

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontFamily: 'Inter',
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: AppColors.textSubtle,
    );
    return Container(
      color: AppColors.background,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: const Row(
        children: [
          Expanded(flex: 2, child: Text('Order', style: style)),
          Expanded(flex: 2, child: Text('Placed', style: style)),
          Expanded(flex: 2, child: Text('Type', style: style)),
          Expanded(flex: 3, child: Text('Table / customer', style: style)),
          Expanded(child: Text('Items', style: style)),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: Text('Total', style: style),
            ),
          ),
          Expanded(flex: 2, child: Text('Status', style: style)),
          SizedBox(width: 40),
        ],
      ),
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({
    required this.order,
    required this.currency,
    required this.expanded,
    required this.partyLabel,
    required this.placedByLine,
    required this.badgeKind,
    required this.onToggle,
    this.kitchenBadge,
    this.onKitchenStatus,
    this.onCancel,
  });

  final Order order;
  final String currency;
  final bool expanded;
  final String partyLabel;
  final String placedByLine;
  final StatusBadgeKind badgeKind;
  final StatusBadgeKind? kitchenBadge;
  final ValueChanged<KitchenStatus>? onKitchenStatus;
  final VoidCallback onToggle;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final created = DateTime.tryParse(order.createdAt)?.toLocal();
    final time = created == null ? '' : DateFormat.jm().format(created);
    final itemCount = order.items.fold<int>(0, (s, i) => s + i.qty);
    final muted = order.isCancelled;
    final fg = muted ? AppColors.textMuted : AppColors.text;
    final rowBg = expanded ? AppColors.primaryTint : AppColors.surface;

    return Column(
      children: [
        Material(
          color: rowBg,
          child: InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: Text(
                      order.displayId,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      time,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        color: muted ? fg : AppColors.textMuted,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      order.orderType.label,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        color: fg,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      partyLabel,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        color: fg,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '$itemCount',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        color: fg,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: MoneyText(
                        order.totalCents,
                        currency: currency,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: fg,
                        style: muted
                            ? const TextStyle(decoration: TextDecoration.lineThrough)
                            : null,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          StatusBadge(kind: badgeKind),
                          if (kitchenBadge != null) StatusBadge(kind: kitchenBadge!),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: IconButton(
                      onPressed: onToggle,
                      icon: Icon(
                        expanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                        size: 20,
                        color: AppColors.textMuted,
                      ),
                      tooltip: expanded ? 'Collapse' : 'Expand',
                      style: IconButton.styleFrom(
                        minimumSize: const Size(32, 32),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (expanded)
          Container(
            width: double.infinity,
            color: rowBg,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: Wrap(
                spacing: 24,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 280, maxWidth: 480),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final item in order.items)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 32,
                                  child: Text(
                                    '${item.qty}×',
                                    style: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    [
                                      item.productName ?? item.productId,
                                      if (item.variantName != null && item.variantName!.isNotEmpty)
                                        item.variantName!,
                                    ].join(' · '),
                                    style: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 13,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ),
                                MoneyText(
                                  item.lineTotalCents,
                                  currency: currency,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w400,
                                  color: AppColors.textMuted,
                                ),
                              ],
                            ),
                          ),
                        if (order.note != null &&
                            order.note!.trim().isNotEmpty &&
                            order.orderType == OrderType.dineIn)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'Note: ${order.note}',
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 12,
                                color: AppColors.textSubtle,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    placedByLine,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      color: AppColors.textSubtle,
                    ),
                  ),
                  if (onKitchenStatus != null &&
                      !order.isCancelled &&
                      order.kitchenStatus != KitchenStatus.served) ...[
                    if (order.kitchenStatus == KitchenStatus.queued)
                      FilledButton(
                        onPressed: () => onKitchenStatus!(KitchenStatus.preparing),
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
                        child: const Text('Start cooking'),
                      ),
                    if (order.kitchenStatus == KitchenStatus.preparing)
                      FilledButton(
                        onPressed: () => onKitchenStatus!(KitchenStatus.ready),
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
                        child: const Text('Mark ready'),
                      ),
                    if (order.kitchenStatus == KitchenStatus.ready)
                      FilledButton(
                        onPressed: () => onKitchenStatus!(KitchenStatus.served),
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
                        child: const Text('Bump served'),
                      ),
                  ],
                  if (onCancel != null)
                    OutlinedButton(
                      onPressed: onCancel,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        foregroundColor: AppColors.danger,
                        side: BorderSide(color: AppColors.danger.withValues(alpha: 0.35)),
                        backgroundColor: AppColors.surface,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      child: const Text(
                        'Cancel order',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        const Divider(height: 1, color: AppColors.border),
      ],
    );
  }
}