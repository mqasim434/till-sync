import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

class WaiterOrdersScreen extends ConsumerStatefulWidget {
  const WaiterOrdersScreen({super.key});

  @override
  ConsumerState<WaiterOrdersScreen> createState() => _WaiterOrdersScreenState();
}

class _WaiterOrdersScreenState extends ConsumerState<WaiterOrdersScreen> {
  bool _refreshing = false;
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshFromHost());
  }

  Future<void> _refreshFromHost() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      final now = DateTime.now();
      final ymd =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final orders = await ref.read(apiClientProvider).fetchOrders(date: ymd);
      for (final order in orders) {
        await ref.read(localDbProvider).upsertOrderFromHost(order);
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  bool _waitingToSync(Order o) => o.syncedAt == null || o.syncedAt!.isEmpty;

  StatusBadgeKind _badgeKind(Order o) {
    return StatusBadge.fromOrderFlags(
          cancelled: o.isCancelled,
          paid: o.isPaid,
          billPrinted: o.isBillPrinted,
          waitingToSync: _waitingToSync(o) && !o.isCancelled && !o.isPaid,
        ) ??
        StatusBadgeKind.open;
  }

  String? _badgeLabel(Order o, StatusBadgeKind kind) {
    if (kind == StatusBadgeKind.unpaid) return 'Billed';
    return null;
  }

  String _partyLabel(Order o) {
    if (o.orderType == OrderType.dineIn) {
      final table = o.tableNumber?.trim();
      if (table != null && table.isNotEmpty) return table;
      return '—';
    }
    final note = o.note?.trim();
    if (note != null && note.isNotEmpty) return '${o.orderType.label} · $note';
    return o.orderType.label;
  }

  String _relativeTime(Order o) {
    final created = DateTime.tryParse(o.createdAt)?.toLocal();
    if (created == null) return '';
    final diff = DateTime.now().difference(created);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min';
    if (diff.inHours < 24) return '${diff.inHours} h ago';
    return DateFormat.jm().format(created);
  }

  String _metaLine(Order o, String currency) {
    final items = o.items.fold(0, (s, i) => s + i.qty);
    final itemBit = items == 1 ? '1 item' : '$items items';
    final time = _relativeTime(o);
    return [
      itemBit,
      Money.format(o.totalCents, currency),
      if (time.isNotEmpty) time,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(ordersProvider).maybeWhen(data: (v) => v, orElse: () => <Order>[]);
    final currency = ref.watch(currencyProvider);
    final now = DateTime.now();
    final today = all.where((o) {
      final created = DateTime.tryParse(o.createdAt)?.toLocal();
      if (created == null) return false;
      return created.year == now.year &&
          created.month == now.month &&
          created.day == now.day;
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final wide = isComfortableMasterDetail(context);
    if (wide && _selectedId == null && today.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _selectedId != null) return;
        setState(() => _selectedId = today.first.id);
      });
    }

    Order? selected;
    if (_selectedId != null) {
      for (final o in today) {
        if (o.id == _selectedId) {
          selected = o;
          break;
        }
      }
    }

    final list = RefreshIndicator(
      onRefresh: _refreshFromHost,
      color: AppColors.primary,
      child: today.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                SizedBox(height: MediaQuery.sizeOf(context).height * 0.2),
                const Icon(Icons.receipt_long_outlined, size: 48, color: AppColors.textSubtle),
                const SizedBox(height: 12),
                const Text(
                  'No orders today yet',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    color: AppColors.textSubtle,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Pull down to refresh',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    color: AppColors.textSubtle,
                    fontSize: 12,
                  ),
                ),
                if (_refreshing) ...[
                  const SizedBox(height: 16),
                  const Center(child: CircularProgressIndicator()),
                ],
              ],
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(wide ? 16 : 16, 12, wide ? 16 : 16, 24),
              itemCount: today.length + 1,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                if (i == 0) {
                  return const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.arrow_downward, size: 14, color: AppColors.textSubtle),
                      SizedBox(width: 6),
                      Text(
                        'Pull down to refresh',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12,
                          color: AppColors.textSubtle,
                        ),
                      ),
                    ],
                  );
                }
                final order = today[i - 1];
                final kind = _badgeKind(order);
                final waiting = kind == StatusBadgeKind.waitingToSync;
                final selectedHere = wide && order.id == _selectedId;
                return _OrderCard(
                  order: order,
                  partyLabel: _partyLabel(order),
                  metaLine: _metaLine(order, currency),
                  kind: kind,
                  badgeLabel: _badgeLabel(order, kind),
                  waitingHint: waiting,
                  selected: selectedHere,
                  onTap: () {
                    if (wide) {
                      setState(() => _selectedId = order.id);
                    } else {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => WaiterOrderDetailScreen(
                            orderId: order.id,
                            currency: currency,
                          ),
                        ),
                      );
                    }
                  },
                );
              },
            ),
    );

    if (!wide) return list;

    final listWidth = (MediaQuery.sizeOf(context).width * 0.42).clamp(300.0, 420.0);

    return Row(
      children: [
        SizedBox(
          width: listWidth,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              border: Border(right: BorderSide(color: AppColors.border)),
            ),
            child: list,
          ),
        ),
        Expanded(
          child: selected == null
              ? const Center(
                  child: Text(
                    'Select an order',
                    style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                  ),
                )
              : _WaiterOrderDetailPane(order: selected, currency: currency),
        ),
      ],
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.order,
    required this.partyLabel,
    required this.metaLine,
    required this.kind,
    required this.badgeLabel,
    required this.waitingHint,
    required this.selected,
    required this.onTap,
  });

  final Order order;
  final String partyLabel;
  final String metaLine;
  final StatusBadgeKind kind;
  final String? badgeLabel;
  final bool waitingHint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final muted = order.isCancelled;
    return Material(
      color: waitingHint ? AppColors.warningBg : AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: EdgeInsets.fromLTRB(
            selected ? 15 : 16,
            selected ? 13 : 14,
            selected ? 15 : 16,
            selected ? 13 : 14,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? AppColors.text
                  : waitingHint
                      ? AppColors.warning
                      : AppColors.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    order.displayId,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: muted ? AppColors.textSubtle : AppColors.text,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      partyLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        color: muted ? AppColors.textSubtle : AppColors.textMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        reverse: true,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            StatusBadge(kind: kind, label: badgeLabel),
                            if (order.kitchenStatus == KitchenStatus.ready) ...[
                              const SizedBox(width: 6),
                              const StatusBadge(kind: StatusBadgeKind.kitchenReady),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                metaLine,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  color: muted ? AppColors.textSubtle : AppColors.textMuted,
                ),
              ),
              if (waitingHint) ...[
                const SizedBox(height: 4),
                const Text(
                  'Saved on this device. Sends when the host is reachable.',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    color: AppColors.warningText,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class WaiterOrderDetailScreen extends ConsumerWidget {
  const WaiterOrderDetailScreen({
    super.key,
    required this.orderId,
    required this.currency,
  });

  final String orderId;
  final String currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(ordersProvider).maybeWhen(data: (v) => v, orElse: () => <Order>[]);
    Order? order;
    for (final o in all) {
      if (o.id == orderId) {
        order = o;
        break;
      }
    }

    if (order == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Order'),
          backgroundColor: AppColors.surface,
        ),
        body: const Center(child: Text('Order not found')),
      );
    }

    final waiting = order.syncedAt == null || order.syncedAt!.isEmpty;
    final kind = StatusBadge.fromOrderFlags(
          cancelled: order.isCancelled,
          paid: order.isPaid,
          billPrinted: order.isBillPrinted,
          waitingToSync: waiting && !order.isCancelled && !order.isPaid,
        ) ??
        StatusBadgeKind.open;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.text,
        title: Text(
          order.displayId,
          style: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: StatusBadge(
                kind: kind,
                label: kind == StatusBadgeKind.unpaid ? 'Billed' : null,
              ),
            ),
          ),
        ],
      ),
      body: _WaiterOrderDetailPane(order: order, currency: currency, phone: true),
    );
  }
}

class _WaiterOrderDetailPane extends ConsumerWidget {
  const _WaiterOrderDetailPane({
    required this.order,
    required this.currency,
    this.phone = false,
  });

  final Order order;
  final String currency;
  final bool phone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(modulesProvider);
    ref.watch(licenseProvider);
    final kitchenOn = ref.read(modulesProvider.notifier).isActive('kitchen');
    final created = DateTime.tryParse(order.createdAt)?.toLocal();
    final time = created == null ? '' : DateFormat('h:mm a').format(created);
    final waiting = order.syncedAt == null || order.syncedAt!.isEmpty;
    final kind = StatusBadge.fromOrderFlags(
          cancelled: order.isCancelled,
          paid: order.isPaid,
          billPrinted: order.isBillPrinted,
          waitingToSync: waiting && !order.isCancelled && !order.isPaid,
        ) ??
        StatusBadgeKind.open;
    final kitchenBadge = kitchenOn && !order.isCancelled
        ? StatusBadge.fromKitchenStatus(order.kitchenStatus)
        : null;

    final tableBit = order.tableNumber?.isNotEmpty == true ? order.tableNumber! : null;
    final headerMeta = [
      order.orderType.label,
      if (tableBit != null) tableBit,
    ].join(' · ');

    final itemsTotal = order.items.fold(0, (s, i) => s + i.lineTotalCents);

    return ListView(
      padding: EdgeInsets.fromLTRB(phone ? 16 : 28, phone ? 12 : 24, phone ? 16 : 28, 32),
      children: [
        if (kitchenOn && order.kitchenStatus == KitchenStatus.ready) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFDDF0E6),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF1E5A3E).withValues(alpha: 0.25)),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                const Text(
                  'Ready to serve',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: Color(0xFF1E5A3E),
                  ),
                ),
                FilledButton(
                  onPressed: () async {
                    try {
                      final updated = await ref
                          .read(apiClientProvider)
                          .patchKitchenTicket(order.id, KitchenStatus.served);
                      await ref.read(localDbProvider).upsertOrderFromHost(updated);
                    } catch (e) {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Could not mark served: $e')),
                      );
                    }
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1E5A3E),
                    minimumSize: const Size(0, 40),
                  ),
                  child: const Text('Mark served'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (!phone)
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                order.displayId,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
              ),
              StatusBadge(
                kind: kind,
                label: kind == StatusBadgeKind.unpaid ? 'Billed' : null,
              ),
              if (kitchenBadge != null) StatusBadge(kind: kitchenBadge),
              Text(
                headerMeta,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          )
        else ...[
          _DetailRow('Type', order.orderType.label),
          _DetailRow('Source', order.isOnline ? 'Online' : 'Tablet'),
          if (tableBit != null) _DetailRow('Table', tableBit),
          if (order.placedByName?.isNotEmpty == true) _DetailRow('Placed by', order.placedByName!),
          if (order.note?.isNotEmpty == true)
            _DetailRow(order.isOnline ? 'Customer' : 'Note', order.note!),
          if (time.isNotEmpty) _DetailRow('Time', time),
          const SizedBox(height: 8),
        ],
        if (!phone) const SizedBox(height: 18),
        if (!phone)
          LayoutBuilder(
            builder: (context, constraints) {
              final stack = constraints.maxWidth < 560;
              final items = _ItemsCard(order: order, currency: currency, itemsTotal: itemsTotal);
              final progress = _ProgressCard(order: order, time: time);
              if (stack) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    items,
                    const SizedBox(height: 12),
                    progress,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: items),
                  const SizedBox(width: 20),
                  SizedBox(width: 260, child: progress),
                ],
              );
            },
          )
        else ...[
          _ItemsCard(order: order, currency: currency, itemsTotal: itemsTotal),
          const SizedBox(height: 12),
          _ProgressCard(order: order, time: time),
          if (order.serviceChargeCents > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  _MoneyRow(
                    'Subtotal',
                    Money.format(order.totalCents - order.serviceChargeCents, currency),
                  ),
                  _MoneyRow(
                    order.orderType == OrderType.delivery ? 'Delivery' : 'Service',
                    Money.format(order.serviceChargeCents, currency),
                  ),
                  const Divider(height: 20),
                  _MoneyRow('Total', Money.format(order.totalCents, currency), bold: true),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({
    required this.order,
    required this.currency,
    required this.itemsTotal,
  });

  final Order order;
  final String currency;
  final int itemsTotal;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (order.items.isEmpty)
            const Text(
              'No items',
              style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
            )
          else
            for (final item in order.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 32,
                      child: Text(
                        '${item.qty}×',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        '${item.productName ?? item.productId}${item.variantName == null || item.variantName!.isEmpty ? '' : ' · ${item.variantName}'}',
                        style: const TextStyle(fontFamily: 'Inter', fontSize: 15),
                      ),
                    ),
                    MoneyText(item.lineTotalCents, currency: currency, fontSize: 15),
                  ],
                ),
              ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.only(top: 12),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.borderStrong, style: BorderStyle.solid)),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Items total',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ),
                MoneyText(itemsTotal, currency: currency, fontSize: 15, fontWeight: FontWeight.w700),
              ],
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Service charge and payment are handled at the counter.',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              color: AppColors.textSubtle,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.order, required this.time});

  final Order order;
  final String time;

  @override
  Widget build(BuildContext context) {
    final placedBy = order.placedByName?.trim();
    final placedLabel = [
      if (time.isNotEmpty) time,
      if (placedBy != null && placedBy.isNotEmpty) 'by $placedBy',
    ].join(' ');

    final steps = <({String title, String? subtitle, bool done})>[
      (title: 'Placed', subtitle: placedLabel.isEmpty ? null : placedLabel, done: true),
      (
        title: 'Kitchen ticket',
        subtitle: order.printedAt != null && order.printedAt!.isNotEmpty
            ? 'Printed${time.isEmpty ? '' : ' $time'}'
            : null,
        done: order.printedAt != null && order.printedAt!.isNotEmpty,
      ),
      (title: 'Bill printed', subtitle: null, done: order.isBillPrinted),
      (title: 'Paid', subtitle: null, done: order.isPaid),
    ];

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Progress',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          for (final step in steps)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    margin: const EdgeInsets.only(top: 4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: step.done ? AppColors.success : null,
                      border: step.done
                          ? null
                          : Border.all(color: const Color(0xFFCFCBC3), width: 2),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          step.title,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14,
                            fontWeight: step.done ? FontWeight.w700 : FontWeight.w500,
                            color: step.done ? AppColors.text : AppColors.textMuted,
                          ),
                        ),
                        if (step.subtitle != null && step.subtitle!.isNotEmpty)
                          Text(
                            step.subtitle!,
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 13,
                              color: AppColors.textSubtle,
                            ),
                          ),
                      ],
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

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: const TextStyle(
                fontFamily: 'Inter',
                color: AppColors.textSubtle,
                fontSize: 13,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MoneyRow extends StatelessWidget {
  const _MoneyRow(this.label, this.value, {this.bold = false});

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontFamily: 'Inter',
      fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
      fontSize: bold ? 16 : 14,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }
}