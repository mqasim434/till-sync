import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../domain/business_day.dart';
import '../../domain/models/models.dart';
import '../../providers.dart';
import '../shared_widgets/day_end_button.dart';
import '../../ui/theme/app_colors.dart';
import '../../ui/widgets/money_text.dart';
import '../../ui/widgets/page_header.dart';
import '../shared_widgets/menu_order_builder.dart';
import 'finish_bill_dialog.dart';

bool _isOrderMissingOnHost(Object error) {
  return '$error'.toLowerCase().contains('order not found');
}

class OrderBoothScreen extends ConsumerStatefulWidget {
  const OrderBoothScreen({super.key});

  @override
  ConsumerState<OrderBoothScreen> createState() => _OrderBoothScreenState();
}

class _OrderBoothScreenState extends ConsumerState<OrderBoothScreen> {
  final Set<String> _billPrintedIds = {};
  bool _refreshing = false;

  Future<void> _refreshFromHost() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await ref.read(businessDayProvider.notifier).refreshFromHost();
      final ymd = ref.read(businessDayProvider).current.dayKey;
      final db = ref.read(localDbProvider);
      final orders = await ref.read(apiClientProvider).fetchOrders();
      final hostIds = <String>{};
      for (final order in orders) {
        hostIds.add(order.id);
        await db.upsertOrderFromHost(order);
        if (order.printedAt != null) {
          _billPrintedIds.add(order.id);
        }
      }

      final unsynced = await db.unsyncedOutbox();
      final keepIds = <String>{};
      for (final row in unsynced) {
        if (row.entityType != 'order') continue;
        try {
          final decoded = jsonDecode(row.payload);
          if (decoded is Map && decoded['id'] is String) {
            keepIds.add(decoded['id'] as String);
          }
        } catch (_) {}
      }
      await db.purgeGhostOrdersForDay(
        dayYmd: ymd,
        hostOrderIds: hostIds,
        keepIds: keepIds,
        businessDayStartedAt: ref.read(businessDayProvider).current.startedAt,
      );

      if (mounted) setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not refresh booth from host: $e')),
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _placeOnlineOrder() async {
    ref.read(cartProvider.notifier).clear();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        final size = MediaQuery.sizeOf(context);
        return Dialog(
          insetPadding: const EdgeInsets.all(24),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: size.width * 0.92,
            height: size.height * 0.9,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
                  child: Row(
                    children: [
                      const Text(
                        'Place online order',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () {
                          ref.read(cartProvider.notifier).clear();
                          Navigator.pop(context);
                        },
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: MenuOrderBuilder(
                    title: 'Online order',
                    showPageTitle: false,
                    orderSource: OrderSource.online,
                    onSubmitted: () {
                      ref.read(cartProvider.notifier).clear();
                      Navigator.pop(context);
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _editOrder(Order order) async {
    ref.read(cartProvider.notifier).clear();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        final size = MediaQuery.sizeOf(context);
        return Dialog(
          insetPadding: const EdgeInsets.all(24),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: size.width * 0.92,
            height: size.height * 0.9,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
                  child: Row(
                    children: [
                      Text(
                        'Edit ${order.displayId}',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () {
                          ref.read(cartProvider.notifier).clear();
                          Navigator.pop(context);
                        },
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: MenuOrderBuilder(
                    title: 'Edit order',
                    showPageTitle: false,
                    orderSource: order.source,
                    editingOrder: order,
                    onSubmitted: () {
                      ref.read(cartProvider.notifier).clear();
                      Navigator.pop(context);
                      _refreshFromHost();
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  bool _isBillPrinted(Order order) {
    return order.printedAt != null || _billPrintedIds.contains(order.id);
  }

  Future<void> _openBill(Order order) async {
    final result = await showFinishBillDialog(context, order: order);
    if (result == null) return;
    if (result.printed || result.order.isBillPrinted) {
      setState(() => _billPrintedIds.add(result.order.id));
    }
    await _refreshFromHost();
  }

  Future<void> _reprint(Order order) async {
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
      final result = await api.applyOrderServiceCharge(
        orderId: order.id,
        serviceChargeCents: order.serviceChargeCents,
      );
      await ref.read(localDbProvider).upsertOrderFromHost(result.order);
      if (!mounted) return;
      final printErr = result.printError?.trim() ?? '';
      final shortErr = printErr.isEmpty
          ? ''
          : printErr.split(RegExp(r'\s+Available:', caseSensitive: false)).first.trim();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.printed
                ? '${order.displayId}: bill reprinted'
                : shortErr.isEmpty
                    ? '${order.displayId}: reprint failed — check printer, order stays billed'
                    : '${order.displayId}: reprint failed — $shortErr',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not reprint: $e')),
      );
    }
  }

  Future<void> _markPaid(Order order) async {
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
      final updated = await api.markOrderPaid(order.id);
      await ref.read(localDbProvider).upsertOrderFromHost(updated);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${order.displayId}: marked paid — moved to Sales')),
      );
    } catch (e) {
      final missing = _isOrderMissingOnHost(e);
      if (missing) {
        try {
          await ref.read(localDbProvider).deleteOrderLocally(order.id);
        } catch (_) {}
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            missing
                ? '${order.displayId} is not on the host (removed from booth).'
                : 'Could not mark paid: $e',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(ordersProvider).maybeWhen(data: (v) => v, orElse: () => <Order>[]);
    final currency = ref.watch(currencyProvider);
    final floor = ref.watch(floorPlanProvider);
    final startedAt = ref.watch(businessDayProvider).current.startedAt;
    final today = all.where((o) {
      return orderInBusinessWindow(o.createdAt, startedAt: startedAt);
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final open = today.where((o) => !o.isCancelled && !_isBillPrinted(o));
    final dineIn = open.where((o) => o.orderType == OrderType.dineIn).toList();
    final takeaway = open.where((o) => o.orderType == OrderType.takeaway).toList();
    final delivery = open.where((o) => o.orderType == OrderType.delivery).toList();
    final billed = today.where((o) => !o.isCancelled && _isBillPrinted(o) && !o.isPaid).toList();
    final wide = MediaQuery.sizeOf(context).width >= 1280;

    final columns = [
      _BoothColumnData(
        title: 'Dine In',
        accent: AppColors.info,
        orders: dineIn,
        mode: _CardMode.open,
      ),
      _BoothColumnData(
        title: 'Takeaway',
        accent: AppColors.warning,
        orders: takeaway,
        mode: _CardMode.open,
      ),
      _BoothColumnData(
        title: 'Delivery',
        accent: AppColors.success,
        orders: delivery,
        mode: _CardMode.open,
      ),
      _BoothColumnData(
        title: 'Billed · Unpaid',
        accent: AppColors.text,
        orders: billed,
        mode: _CardMode.billed,
        footerNote: 'Cancelled orders stay in Orders only.',
      ),
    ];

    return ColoredBox(
      color: AppColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            title: 'Order booth',
            subtitle: "Today's open orders. Add the charge, print the bill, then mark paid.",
            actions: [
              const DayEndButton(),
              OutlinedButton.icon(
                onPressed: _refreshing ? null : _refreshFromHost,
                icon: _refreshing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh, size: 16),
                label: const Text('Refresh'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
              ),
              FilledButton.icon(
                onPressed: _placeOnlineOrder,
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Place online order'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: const [
                _FlowChip(step: '1', label: 'Placed: kitchen ticket prints'),
                _FlowChip(step: '2', label: 'Add service / delivery charge'),
                _FlowChip(step: '3', label: 'Print bill: moves to Billed'),
                _FlowChip(step: '4', label: 'Mark paid: goes to Sales'),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < columns.length; i++) ...[
                          if (i > 0) const SizedBox(width: 16),
                          Expanded(
                            child: _BoothColumn(
                              data: columns[i],
                              currency: currency,
                              floor: floor,
                              onEdit: _editOrder,
                              onBill: _openBill,
                              onReprint: _reprint,
                              onMarkPaid: _markPaid,
                            ),
                          ),
                        ],
                      ],
                    )
                  : ListView(
                      children: [
                        for (final col in columns) ...[
                          SizedBox(
                            height: 420,
                            child: _BoothColumn(
                              data: col,
                              currency: currency,
                              floor: floor,
                              onEdit: _editOrder,
                              onBill: _openBill,
                              onReprint: _reprint,
                              onMarkPaid: _markPaid,
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _CardMode { open, billed }

class _BoothColumnData {
  const _BoothColumnData({
    required this.title,
    required this.accent,
    required this.orders,
    required this.mode,
    this.footerNote,
  });

  final String title;
  final Color accent;
  final List<Order> orders;
  final _CardMode mode;
  final String? footerNote;
}

class _FlowChip extends StatelessWidget {
  const _FlowChip({required this.step, required this.label});

  final String step;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            step,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.text,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              color: AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _BoothColumn extends StatelessWidget {
  const _BoothColumn({
    required this.data,
    required this.currency,
    required this.floor,
    required this.onEdit,
    required this.onBill,
    required this.onReprint,
    required this.onMarkPaid,
  });

  final _BoothColumnData data;
  final String currency;
  final FloorPlan floor;
  final ValueChanged<Order> onEdit;
  final ValueChanged<Order> onBill;
  final ValueChanged<Order> onReprint;
  final ValueChanged<Order> onMarkPaid;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceSunken,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 10),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: data.accent, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    data.title,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.text,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${data.orders.length}',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      color: Color(0xFF3F3F46),
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: data.orders.isEmpty
                ? const Center(
                    child: Text(
                      'No orders yet today',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        color: AppColors.textSubtle,
                        fontSize: 13,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: data.orders.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, i) {
                      final order = data.orders[i];
                      return _BoothOrderCard(
                        key: ValueKey(order.id),
                        order: order,
                        currency: currency,
                        floor: floor,
                        mode: data.mode,
                        onEdit: () => onEdit(order),
                        onBill: () => onBill(order),
                        onReprint: () => onReprint(order),
                        onMarkPaid: () => onMarkPaid(order),
                      );
                    },
                  ),
          ),
          if (data.footerNote != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 4),
              child: Text(
                data.footerNote!,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  color: AppColors.textSubtle,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BoothOrderCard extends StatelessWidget {
  const _BoothOrderCard({
    super.key,
    required this.order,
    required this.currency,
    required this.floor,
    required this.mode,
    required this.onEdit,
    required this.onBill,
    required this.onReprint,
    required this.onMarkPaid,
  });

  final Order order;
  final String currency;
  final FloorPlan floor;
  final _CardMode mode;
  final VoidCallback onEdit;
  final VoidCallback onBill;
  final VoidCallback onReprint;
  final VoidCallback onMarkPaid;

  String _itemLabel(OrderItem item) {
    final name = item.productName ?? item.productId;
    final v = item.variantName?.trim();
    if (v == null || v.isEmpty) return name;
    return '$name · $v';
  }

  String _typeChip() {
    if (order.orderType == OrderType.dineIn) {
      final table = order.tableNumber;
      return table == null || table.isEmpty ? 'Dine in' : 'Dine in · $table';
    }
    return order.orderType.label;
  }

  Color get _typeFg {
    switch (order.orderType) {
      case OrderType.delivery:
        return const Color(0xFF0F766E);
      case OrderType.takeaway:
        return AppColors.warningText;
      case OrderType.dineIn:
        return AppColors.info;
    }
  }

  Color get _typeBg {
    switch (order.orderType) {
      case OrderType.delivery:
        return const Color(0xFFE6F6F3);
      case OrderType.takeaway:
        return AppColors.warningBg;
      case OrderType.dineIn:
        return AppColors.infoBg;
    }
  }

  String _subtitle() {
    DiningTable? table;
    if (order.tableId != null) {
      for (final t in floor.tables) {
        if (t.id == order.tableId) {
          table = t;
          break;
        }
      }
    }
    final parts = <String>[];
    if (table?.hallName != null && table!.hallName!.isNotEmpty) {
      parts.add(table.hallName!);
    } else if (order.tableNumber != null && order.tableNumber!.isNotEmpty && order.orderType == OrderType.dineIn) {
      parts.add(order.tableNumber!);
    }
    if (order.isOnline) {
      if (order.note != null && order.note!.isNotEmpty) parts.add(order.note!);
      if (order.tableNumber != null &&
          order.tableNumber!.isNotEmpty &&
          order.orderType != OrderType.dineIn) {
        parts.add(order.tableNumber!);
      }
    } else if (order.placedByName != null && order.placedByName!.isNotEmpty) {
      parts.add('Waiter ${order.placedByName}');
    }
    return parts.join(' · ');
  }

  String _age() {
    final created = DateTime.tryParse(order.createdAt)?.toLocal();
    if (created == null) return '';
    if (mode == _CardMode.billed && order.printedAt != null) {
      final printed = DateTime.tryParse(order.printedAt!)?.toLocal();
      if (printed != null) return 'Bill ${DateFormat.jm().format(printed)}';
    }
    final mins = DateTime.now().difference(created).inMinutes;
    if (mins <= 0) return 'now';
    return '$mins min';
  }

  bool get _synced => order.syncedAt != null && order.syncedAt!.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final itemsSubtotal = (order.totalCents - order.serviceChargeCents).clamp(0, 1 << 30);
    final age = _age();
    final late = () {
      final created = DateTime.tryParse(order.createdAt)?.toLocal();
      if (created == null) return false;
      return DateTime.now().difference(created).inMinutes >= 12 && mode == _CardMode.open;
    }();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                order.displayId,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: _typeBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _typeChip(),
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _typeFg,
                  ),
                ),
              ),
              const Spacer(),
              if (age.isNotEmpty)
                Text(
                  age,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    fontWeight: late ? FontWeight.w600 : FontWeight.w400,
                    color: late ? AppColors.warning : AppColors.textSubtle,
                  ),
                ),
            ],
          ),
          if (_subtitle().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              _subtitle(),
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 12,
                color: AppColors.textSubtle,
              ),
            ),
          ],
          if (mode == _CardMode.open) ...[
            const SizedBox(height: 8),
            for (final item in order.items.take(6))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 22,
                      child: Text(
                        '${item.qty}×',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        _itemLabel(item),
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          color: Color(0xFF3F3F46),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (order.items.length > 6)
              Text(
                '+${order.items.length - 6} more',
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  color: AppColors.textSubtle,
                ),
              ),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  _synced ? Icons.check : Icons.schedule,
                  size: 14,
                  color: _synced ? AppColors.successText : AppColors.warningText,
                ),
                const SizedBox(width: 6),
                Text(
                  _synced ? 'Kitchen ticket printed' : 'Kitchen ticket queued',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    color: _synced ? AppColors.successText : AppColors.warningText,
                  ),
                ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 8),
            _MoneyRow(label: 'Items', cents: itemsSubtotal, currency: currency),
            if (order.serviceChargeCents > 0)
              _MoneyRow(
                label: order.orderType == OrderType.delivery ? 'Delivery charge' : 'Service charge',
                cents: order.serviceChargeCents,
                currency: currency,
              ),
          ],
          const SizedBox(height: 10),
          const Divider(height: 1, color: Color(0xFFF0EEEA)),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final actions = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (mode == _CardMode.open) ...[
                    OutlinedButton(
                      onPressed: onEdit,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      child: const Text('Edit'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: onBill,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      child: const Text('Bill'),
                    ),
                  ] else ...[
                    OutlinedButton(
                      onPressed: onReprint,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(36, 36),
                        padding: EdgeInsets.zero,
                      ),
                      child: const Icon(Icons.print_outlined, size: 16),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: onMarkPaid,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.success,
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      child: const Text('Mark paid'),
                    ),
                  ],
                ],
              );
              final total = FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: MoneyText(
                  order.totalCents,
                  currency: currency,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              );
              // Narrow booth columns: stack so total and actions never overlap.
              if (constraints.maxWidth < 280) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(alignment: Alignment.centerLeft, child: total),
                    const SizedBox(height: 8),
                    Align(alignment: Alignment.centerRight, child: actions),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: total),
                  const SizedBox(width: 8),
                  actions,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _MoneyRow extends StatelessWidget {
  const _MoneyRow({
    required this.label,
    required this.cents,
    required this.currency,
  });

  final String label;
  final int cents;
  final String currency;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                color: AppColors.textMuted,
              ),
            ),
          ),
          MoneyText(cents, currency: currency, fontSize: 13, fontWeight: FontWeight.w400, color: AppColors.textMuted),
        ],
      ),
    );
  }
}
