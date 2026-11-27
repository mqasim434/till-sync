import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';

class WaiterOrdersScreen extends ConsumerStatefulWidget {
  const WaiterOrdersScreen({super.key});

  @override
  ConsumerState<WaiterOrdersScreen> createState() => _WaiterOrdersScreenState();
}

class _WaiterOrdersScreenState extends ConsumerState<WaiterOrdersScreen> {
  bool _refreshing = false;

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

  @override
  Widget build(BuildContext context) {
    final all = ref
        .watch(ordersProvider)
        .maybeWhen(data: (v) => v, orElse: () => <Order>[]);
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

    return RefreshIndicator(
      onRefresh: _refreshFromHost,
      child: today.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                SizedBox(height: MediaQuery.sizeOf(context).height * 0.25),
                Icon(
                  Icons.receipt_long_outlined,
                  size: 48,
                  color: TillColors.muted.withValues(alpha: 0.7),
                ),
                const SizedBox(height: 12),
                const Text(
                  'No orders today yet',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: TillColors.muted, fontSize: 16),
                ),
                if (_refreshing) ...[
                  const SizedBox(height: 16),
                  const Center(child: CircularProgressIndicator()),
                ],
              ],
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: today.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final order = today[i];
                return _OrderListTile(
                  order: order,
                  currency: currency,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => WaiterOrderDetailScreen(
                          orderId: order.id,
                          currency: currency,
                        ),
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}

class _OrderListTile extends StatelessWidget {
  const _OrderListTile({
    required this.order,
    required this.currency,
    required this.onTap,
  });

  final Order order;
  final String currency;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final created = DateTime.tryParse(order.createdAt)?.toLocal();
    final time = created == null ? '' : DateFormat.jm().format(created);
    final table = order.tableNumber?.isNotEmpty == true ? order.tableNumber! : null;
    final subtitle = [
      order.orderType.label,
      if (order.isOnline) 'Online',
      if (table != null) table,
      if (!order.isOnline && (order.placedByName?.isNotEmpty ?? false))
        order.placedByName!,
    ].join(' · ');

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0x80C6C6CD)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          order.displayId,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(width: 8),
                        _StatusChip(order: order),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: TillColors.muted,
                        fontSize: 13,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (time.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        time,
                        style: const TextStyle(
                          color: TillColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                Money.format(order.totalCents, currency),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right, color: TillColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final cancelled = order.isCancelled;
    final billed = order.isBillPrinted;
    final label = cancelled
        ? 'Cancelled'
        : billed
            ? 'Billed'
            : 'Open';
    final bg = cancelled
        ? TillColors.dangerSoft
        : billed
            ? const Color(0xFFE6E8EA)
            : TillColors.successSoft;
    final fg = cancelled
        ? const Color(0xFF991B1B)
        : billed
            ? TillColors.ink
            : const Color(0xFF065F46);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontWeight: FontWeight.w700,
          fontSize: 11,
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
    final all = ref
        .watch(ordersProvider)
        .maybeWhen(data: (v) => v, orElse: () => <Order>[]);
    Order? order;
    for (final o in all) {
      if (o.id == orderId) {
        order = o;
        break;
      }
    }

    if (order == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Order')),
        body: const Center(child: Text('Order not found')),
      );
    }

    final created = DateTime.tryParse(order.createdAt)?.toLocal();
    final time = created == null
        ? ''
        : DateFormat('MMM d · ').add_jm().format(created);
    final chargeLabel =
        order.orderType == OrderType.delivery ? 'Delivery' : 'Service';
    final subtotal = order.totalCents - order.serviceChargeCents;

    return Scaffold(
      backgroundColor: TillColors.canvas,
      appBar: AppBar(
        title: Text(order.displayId),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(child: _StatusChip(order: order)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _DetailRow('Type', order.orderType.label),
                  _DetailRow(
                    'Source',
                    order.isOnline ? 'Online' : 'Tablet',
                  ),
                  if (order.tableNumber?.isNotEmpty == true)
                    _DetailRow('Table', order.tableNumber!),
                  if (order.placedByName?.isNotEmpty == true)
                    _DetailRow('Placed by', order.placedByName!),
                  if (order.note?.isNotEmpty == true)
                    _DetailRow(
                      order.isOnline ? 'Customer' : 'Note',
                      order.note!,
                    ),
                  if (time.isNotEmpty) _DetailRow('Time', time),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Items',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (order.items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: Text(
                        'No items',
                        style: TextStyle(color: TillColors.muted),
                      ),
                    )
                  else
                    for (final item in order.items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 28,
                              child: Text(
                                '${item.qty}×',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                '${item.productName ?? item.productId}${item.variantName == null || item.variantName!.isEmpty ? '' : ' (${item.variantName})'}',
                                style: const TextStyle(height: 1.3),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              Money.format(item.lineTotalCents, currency),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _MoneyRow('Subtotal', Money.format(subtotal, currency)),
                  if (order.serviceChargeCents > 0)
                    _MoneyRow(
                      chargeLabel,
                      Money.format(order.serviceChargeCents, currency),
                    ),
                  const Divider(height: 20),
                  _MoneyRow(
                    'Total',
                    Money.format(order.totalCents, currency),
                    bold: true,
                  ),
                ],
              ),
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
              style: const TextStyle(color: TillColors.muted, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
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
