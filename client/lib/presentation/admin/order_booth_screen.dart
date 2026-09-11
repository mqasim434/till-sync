import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';
import '../shared_widgets/menu_order_builder.dart';

class OrderBoothScreen extends ConsumerStatefulWidget {
  const OrderBoothScreen({super.key});

  @override
  ConsumerState<OrderBoothScreen> createState() => _OrderBoothScreenState();
}

class _OrderBoothScreenState extends ConsumerState<OrderBoothScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshFromHost());
  }

  Future<void> _refreshFromHost() async {
    try {
      final now = DateTime.now();
      final ymd =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final orders = await ref.read(apiClientProvider).fetchOrders(date: ymd);
      for (final order in orders) {
        await ref.read(localDbProvider).upsertOrderFromHost(order);
      }
    } catch (_) {}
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
                      const Text('Place online order', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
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

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(ordersProvider).maybeWhen(data: (v) => v, orElse: () => <Order>[]);
    final currency = ref.watch(currencyProvider);
    final now = DateTime.now();
    final today = all.where((o) {
      final created = DateTime.tryParse(o.createdAt)?.toLocal();
      if (created == null) return false;
      return created.year == now.year && created.month == now.month && created.day == now.day;
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final tablet = today.where((o) => o.source == OrderSource.tablet).toList();
    final online = today.where((o) => o.source == OrderSource.online).toList();
    final wide = MediaQuery.sizeOf(context).width >= 1100;

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Order booth', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w700, letterSpacing: -0.72)),
                    SizedBox(height: 8),
                    Text(
                      'Tablet orders from waiters, phone orders entered here, and the full queue in time order.',
                      style: TextStyle(color: TillColors.muted, fontSize: 16),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _placeOnlineOrder,
                icon: const Icon(Icons.phone_in_talk_outlined, size: 16),
                label: const Text('Place online order'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Expanded(
            child: wide
                ? Row(
                    children: [
                      Expanded(child: _column('Tablet orders', tablet, currency, const Color(0xFFDBEAFE), TillColors.primary)),
                      const SizedBox(width: 16),
                      Expanded(child: _column('Online orders', online, currency, const Color(0xFFD1FAE5), const Color(0xFF047857))),
                      const SizedBox(width: 16),
                      Expanded(child: _column('All orders', today, currency, const Color(0xFFE6E8EA), TillColors.ink)),
                    ],
                  )
                : ListView(
                    children: [
                      SizedBox(height: 360, child: _column('Tablet orders', tablet, currency, const Color(0xFFDBEAFE), TillColors.primary)),
                      const SizedBox(height: 16),
                      SizedBox(height: 360, child: _column('Online orders', online, currency, const Color(0xFFD1FAE5), const Color(0xFF047857))),
                      const SizedBox(height: 16),
                      SizedBox(height: 360, child: _column('All orders', today, currency, const Color(0xFFE6E8EA), TillColors.ink)),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _column(String title, List<Order> orders, String currency, Color badge, Color accent) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(color: badge.withValues(alpha: 0.55), border: Border(bottom: BorderSide(color: accent.withValues(alpha: 0.12)))),
            child: Row(
              children: [
                Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: accent)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                  child: Text('${orders.length}', style: TextStyle(fontWeight: FontWeight.w700, color: accent)),
                ),
              ],
            ),
          ),
          Expanded(
            child: orders.isEmpty
                ? const Center(child: Text('No orders yet today', style: TextStyle(color: TillColors.muted)))
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: orders.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) => _OrderCard(order: orders[i], currency: currency),
                  ),
          ),
        ],
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order, required this.currency});

  final Order order;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final created = DateTime.tryParse(order.createdAt)?.toLocal();
    final time = created == null ? '' : DateFormat.jm().format(created);
    final itemCount = order.items.fold<int>(0, (s, i) => s + i.qty);
    final tableLabel = order.isOnline
        ? (order.tableNumber?.isNotEmpty == true ? order.tableNumber! : '')
        : (order.tableNumber?.isNotEmpty == true ? 'T${order.tableNumber}' : '');
    final who = order.isOnline ? (order.note ?? '') : (order.placedByName ?? '');
    return Opacity(
      opacity: order.isCancelled ? 0.55 : 1,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0x80C6C6CD)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(order.displayId, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                Text(
                  order.isOnline ? '(Online)' : '(Tablet)',
                  style: TextStyle(
                    color: order.isOnline ? const Color(0xFF047857) : TillColors.primary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
                Text(
                  tableLabel.isEmpty ? '—' : tableLabel,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                Flexible(
                  fit: FlexFit.loose,
                  child: Text(
                    who.isEmpty ? '—' : who,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: order.isCancelled ? TillColors.danger : TillColors.muted,
                      fontSize: 13,
                    ),
                  ),
                ),
                Text(
                  order.isCancelled ? 'Cancelled · $time' : time,
                  style: TextStyle(
                    color: order.isCancelled ? TillColors.danger : TillColors.muted,
                    fontSize: 12,
                    fontWeight: order.isCancelled ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
            if (order.items.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final item in order.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '${item.qty} × ${item.productName ?? item.productId}${item.variantName == null || item.variantName!.isEmpty ? '' : ' (${item.variantName})'}',
                    style: const TextStyle(fontSize: 12, height: 1.25),
                  ),
                ),
              const SizedBox(height: 2),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  '$itemCount · ${Money.format(order.totalCents, currency)}',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
