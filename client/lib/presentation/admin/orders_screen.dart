import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/api/api_client.dart';
import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';

class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key, this.query = ''});

  final String query;

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  late DateTime _day;
  final _expanded = <String>{};

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _day = DateTime(now.year, now.month, now.day);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshFromHost());
  }

  Future<void> _pickCustom() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() => _day = DateTime(picked.year, picked.month, picked.day));
      await _refreshFromHost();
    }
  }

  Future<void> _refreshFromHost() async {
    try {
      final ymd =
          '${_day.year.toString().padLeft(4, '0')}-${_day.month.toString().padLeft(2, '0')}-${_day.day.toString().padLeft(2, '0')}';
      final orders = await ref.read(apiClientProvider).fetchOrders(date: ymd);
      for (final order in orders) {
        await ref.read(localDbProvider).upsertOrderFromHost(order);
      }
    } catch (_) {}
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

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(ordersProvider).maybeWhen(data: (v) => v, orElse: () => <Order>[]);
    final currency = ref.watch(currencyProvider);
    final q = widget.query.toLowerCase();
    final rows = all.where((o) {
      final created = DateTime.tryParse(o.createdAt)?.toLocal();
      if (created == null) return false;
      final sameDay = created.year == _day.year && created.month == _day.month && created.day == _day.day;
      if (!sameDay) return false;
      if (q.isEmpty) return true;
      return o.displayId.toLowerCase().contains(q) ||
          o.id.toLowerCase().contains(q) ||
          (o.tableNumber ?? '').toLowerCase().contains(q) ||
          (o.placedByName ?? '').toLowerCase().contains(q);
    }).toList();

    final today = DateTime.now();
    final isToday = _day.year == today.year && _day.month == today.month && _day.day == today.day;
    final yesterday = DateTime(today.year, today.month, today.day).subtract(const Duration(days: 1));
    final isYesterday = _day == yesterday;

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text('Live Orders', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w700, letterSpacing: -0.72)),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: TillColors.successSoft, borderRadius: BorderRadius.circular(20)),
                child: const Row(
                  children: [
                    Icon(Icons.circle, size: 8, color: TillColors.success),
                    SizedBox(width: 6),
                    Text('Live Receiving', style: TextStyle(color: Color(0xFF065F46), fontWeight: FontWeight.w600, fontSize: 12)),
                  ],
                ),
              ),
              const Spacer(),
              _seg('Today', isToday, () {
                final n = DateTime.now();
                setState(() => _day = DateTime(n.year, n.month, n.day));
                _refreshFromHost();
              }),
              _seg('Yesterday', isYesterday, () {
                setState(() => _day = yesterday);
                _refreshFromHost();
              }),
              _seg('Custom', !isToday && !isYesterday, _pickCustom, icon: Icons.calendar_today_outlined),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Card(
              child: ListView(
                children: [
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    child: Row(
                      children: [
                        Expanded(flex: 3, child: Text('Order Details', style: TextStyle(color: TillColors.muted, fontWeight: FontWeight.w600))),
                        Expanded(child: Text('Table', style: TextStyle(color: TillColors.muted, fontWeight: FontWeight.w600))),
                        Expanded(child: Text('Items', style: TextStyle(color: TillColors.muted, fontWeight: FontWeight.w600))),
                        Expanded(child: Text('Total', style: TextStyle(color: TillColors.muted, fontWeight: FontWeight.w600))),
                        Expanded(child: Text('Status', style: TextStyle(color: TillColors.muted, fontWeight: FontWeight.w600))),
                        SizedBox(width: 40),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  if (rows.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(48),
                      child: Center(child: Text('No orders for this date', style: TextStyle(color: TillColors.muted))),
                    ),
                  for (final order in rows) _orderTile(order, currency),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _orderTile(Order order, String currency) {
    final created = DateTime.tryParse(order.createdAt)?.toLocal();
    final time = created == null ? '' : DateFormat.jm().format(created);
    final open = _expanded.contains(order.id);
    return Column(
      children: [
        InkWell(
          onTap: () => setState(() {
            if (open) {
              _expanded.remove(order.id);
            } else {
              _expanded.add(order.id);
            }
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(order.displayId, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(time, style: const TextStyle(color: TillColors.muted, fontSize: 12)),
                    ],
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: order.isOnline ? const Color(0xFFD1FAE5) : const Color(0xFFDBEAFE),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        [
                          order.orderType.label,
                          if (order.isOnline)
                            'Online'
                          else if (order.tableNumber?.isNotEmpty == true)
                            order.tableNumber!
                          else
                            'Bar',
                        ].join(' · '),
                        style: TextStyle(
                          color: order.isOnline ? const Color(0xFF047857) : TillColors.primary,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(child: Text('${order.items.fold<int>(0, (s, i) => s + i.qty)} items')),
                Expanded(child: Text(Money.format(order.totalCents, currency), style: const TextStyle(fontWeight: FontWeight.w700))),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: order.isCancelled
                            ? TillColors.dangerSoft
                            : order.isPaid
                                ? TillColors.successSoft
                                : const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        order.isCancelled
                            ? 'Cancelled'
                            : order.isPaid
                                ? 'Paid'
                                : order.isBillPrinted
                                    ? 'Unpaid'
                                    : 'Open',
                        style: TextStyle(
                          color: order.isCancelled
                              ? const Color(0xFF991B1B)
                              : order.isPaid
                                  ? const Color(0xFF065F46)
                                  : const Color(0xFFB45309),
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ),
                Icon(open ? Icons.expand_less : Icons.expand_more),
              ],
            ),
          ),
        ),
        if (open)
          Container(
            width: double.infinity,
            color: const Color(0x80F7F9FB),
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final item in order.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '${item.qty} × ${item.productName ?? item.productId}${item.variantName == null || item.variantName!.isEmpty ? '' : ' (${item.variantName})'}  ·  ${Money.format(item.lineTotalCents, currency)}',
                    ),
                  ),
                if (order.note != null) Text('Note: ${order.note}', style: const TextStyle(color: TillColors.muted)),
                Text('Type: ${order.orderType.label}', style: const TextStyle(color: TillColors.muted)),
                if (!order.isCancelled)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => _cancel(order),
                      child: const Text('Cancel order', style: TextStyle(color: TillColors.danger)),
                    ),
                  ),
              ],
            ),
          ),
        const Divider(height: 1),
      ],
    );
  }

  Widget _seg(String label, bool selected, VoidCallback onTap, {IconData? icon}) {
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Material(
        color: selected ? Colors.white : Colors.transparent,
        elevation: selected ? 1 : 0,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0x80C6C6CD)),
            ),
            child: Row(
              children: [
                if (icon != null) ...[Icon(icon, size: 14), const SizedBox(width: 6)],
                Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
