import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';
import '../shared_widgets/menu_order_builder.dart';

/// True only for host business 404s about a missing order — not generic route/API 404s.
bool _isOrderMissingOnHost(Object error) {
  final msg = '$error'.toLowerCase();
  return msg.contains('order not found');
}

class OrderBoothScreen extends ConsumerStatefulWidget {
  const OrderBoothScreen({super.key});

  @override
  ConsumerState<OrderBoothScreen> createState() => _OrderBoothScreenState();
}

class _OrderBoothScreenState extends ConsumerState<OrderBoothScreen> {
  final Set<String> _billPrintedIds = {};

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
      final db = ref.read(localDbProvider);
      final orders = await ref.read(apiClientProvider).fetchOrders(date: ymd);
      final hostIds = <String>{};
      for (final order in orders) {
        hostIds.add(order.id);
        await db.upsertOrderFromHost(order);
        if (order.printedAt != null) {
          _billPrintedIds.add(order.id);
        }
      }

      // Drop ghost cards left after SQL deletes / host restore while app stayed open.
      // Keep pending + permanently-failed outbox orders so a failed sync cannot wipe the card.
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
      );

      if (mounted) setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not refresh booth from host: $e')),
      );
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
    }).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final open = today.where((o) => !o.isCancelled && !_isBillPrinted(o));
    final tablet = open.where((o) => o.source == OrderSource.tablet).toList();
    final onlineDelivery = open
        .where(
          (o) =>
              o.source == OrderSource.online &&
              o.orderType == OrderType.delivery,
        )
        .toList();
    final onlineTakeaway = open
        .where(
          (o) =>
              o.source == OrderSource.online &&
              o.orderType != OrderType.delivery,
        )
        .toList();
    // Billed but unpaid — leave when Mark paid (then appears in Sales).
    final completed = today
        .where((o) => !o.isCancelled && _isBillPrinted(o) && !o.isPaid)
        .toList();
    final wide = MediaQuery.sizeOf(context).width >= 1280;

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
                    Text(
                      'Order booth',
                      style: TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.72,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Kitchen ticket prints on place. Print the bill to move to All orders (Unpaid). Mark paid to send it to Sales. Cancelled orders stay in Orders only.',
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
                      Expanded(
                        child: _column(
                          'Tablet orders',
                          tablet,
                          currency,
                          const Color(0xFFDBEAFE),
                          TillColors.primary,
                          showCharge: true,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _column(
                          'Online (Delivery)',
                          onlineDelivery,
                          currency,
                          const Color(0xFFD1FAE5),
                          const Color(0xFF047857),
                          showCharge: true,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _column(
                          'Online (Takeaway)',
                          onlineTakeaway,
                          currency,
                          const Color(0xFFFEF3C7),
                          const Color(0xFFB45309),
                          showCharge: true,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _column(
                          'All orders',
                          completed,
                          currency,
                          const Color(0xFFE6E8EA),
                          TillColors.ink,
                          showCharge: false,
                          showMarkPaid: true,
                        ),
                      ),
                    ],
                  )
                : ListView(
                    children: [
                      SizedBox(
                        height: 360,
                        child: _column(
                          'Tablet orders',
                          tablet,
                          currency,
                          const Color(0xFFDBEAFE),
                          TillColors.primary,
                          showCharge: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 360,
                        child: _column(
                          'Online (Delivery)',
                          onlineDelivery,
                          currency,
                          const Color(0xFFD1FAE5),
                          const Color(0xFF047857),
                          showCharge: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 360,
                        child: _column(
                          'Online (Takeaway)',
                          onlineTakeaway,
                          currency,
                          const Color(0xFFFEF3C7),
                          const Color(0xFFB45309),
                          showCharge: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 360,
                        child: _column(
                          'All orders',
                          completed,
                          currency,
                          const Color(0xFFE6E8EA),
                          TillColors.ink,
                          showCharge: false,
                          showMarkPaid: true,
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  bool _isBillPrinted(Order order) {
    return order.printedAt != null || _billPrintedIds.contains(order.id);
  }

  Widget _column(
    String title,
    List<Order> orders,
    String currency,
    Color badge,
    Color accent, {
    required bool showCharge,
    bool showMarkPaid = false,
  }) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: badge.withValues(alpha: 0.55),
              border: Border(
                bottom: BorderSide(color: accent.withValues(alpha: 0.12)),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: accent,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${orders.length}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: orders.isEmpty
                ? const Center(
                    child: Text(
                      'No orders yet today',
                      style: TextStyle(color: TillColors.muted),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: orders.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final order = orders[i];
                      final billPrinted = _isBillPrinted(order);
                      final allowCharge =
                          showCharge && !order.isCancelled && !billPrinted;
                      return _OrderCard(
                        // Stable key so charge-field State is not reused on another order
                        // after Print bill removes/reorders cards in the list.
                        key: ValueKey(order.id),
                        order: order,
                        currency: currency,
                        showChargeField: allowCharge,
                        showMarkPaid: showMarkPaid && !order.isPaid,
                        billPrinted: billPrinted,
                        onBillPrinted: (id) =>
                            setState(() => _billPrintedIds.add(id)),
                        onEdit: allowCharge ? () => _editOrder(order) : null,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _OrderCard extends ConsumerStatefulWidget {
  const _OrderCard({
    super.key,
    required this.order,
    required this.currency,
    required this.showChargeField,
    required this.showMarkPaid,
    required this.billPrinted,
    required this.onBillPrinted,
    this.onEdit,
  });

  final Order order;
  final String currency;
  final bool showChargeField;
  final bool showMarkPaid;
  final bool billPrinted;
  final ValueChanged<String> onBillPrinted;
  final VoidCallback? onEdit;

  @override
  ConsumerState<_OrderCard> createState() => _OrderCardState();
}

class _OrderCardState extends ConsumerState<_OrderCard> {
  late final TextEditingController _charge;
  bool _busy = false;

  String _formatCents(int cents) =>
      (cents / 100).toStringAsFixed(cents % 100 == 0 ? 0 : 2);

  String _initialChargeText(Order order) {
    if (order.serviceChargeCents > 0) {
      return _formatCents(order.serviceChargeCents);
    }
    final mode = ref.read(serviceChargeModeProvider);
    final bps = ref.read(serviceChargeBpsProvider);
    if (mode == ServiceChargeMode.fixed && bps > 0) {
      final subtotal = order.totalCents - order.serviceChargeCents;
      final suggested = (subtotal * bps / 10000).round();
      if (suggested > 0) return _formatCents(suggested);
    }
    return '';
  }

  @override
  void initState() {
    super.initState();
    _charge = TextEditingController(text: _initialChargeText(widget.order));
  }

  @override
  void didUpdateWidget(covariant _OrderCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // If the same State ever gets a different order, reset the charge field.
    if (oldWidget.order.id != widget.order.id) {
      _charge.text = _initialChargeText(widget.order);
      return;
    }
    if (oldWidget.order.serviceChargeCents != widget.order.serviceChargeCents &&
        widget.order.serviceChargeCents > 0) {
      final next = _formatCents(widget.order.serviceChargeCents);
      if (_charge.text != next) _charge.text = next;
    }
  }

  @override
  void dispose() {
    _charge.dispose();
    super.dispose();
  }

  String get _chargeLabel =>
      widget.order.orderType == OrderType.delivery ? 'Delivery' : 'Service';

  Future<void> _applyAndPrint() async {
    if (_busy || widget.order.isCancelled) return;
    // Empty field means 0 — matches host "0 allowed" and avoids false validation.
    final trimmedCharge = _charge.text.trim();
    final cents = trimmedCharge.isEmpty ? 0 : Money.tryParseToCents(trimmedCharge);
    if (cents == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Enter a valid ${_chargeLabel.toLowerCase()} amount (0 allowed)',
          ),
        ),
      );
      return;
    }
    setState(() => _busy = true);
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
        orderId: widget.order.id,
        serviceChargeCents: cents,
      );
      await ref.read(localDbProvider).upsertOrderFromHost(result.order);
      if (!mounted) return;
      if (result.printed) {
        widget.onBillPrinted(widget.order.id);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${widget.order.displayId}: moved to All orders'),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${widget.order.displayId}: ${_chargeLabel.toLowerCase()} saved, but print failed'
              '${result.printError != null ? ': ${result.printError}' : ''}. '
              'Fix the printer and try Print bill again.',
            ),
          ),
        );
      }
    } catch (e) {
      // Only purge local row when host says the *order* is missing — not route/API 404s.
      final missingOnHost = _isOrderMissingOnHost(e);
      if (missingOnHost) {
        try {
          await ref.read(localDbProvider).deleteOrderLocally(widget.order.id);
        } catch (_) {}
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            missingOnHost
                ? '${widget.order.displayId} is not on the host (removed from booth). '
                    'Ask waiter to place the order again, then print bill.'
                : 'Could not print bill: $e',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markPaid() async {
    if (_busy || widget.order.isCancelled || widget.order.isPaid) return;
    setState(() => _busy = true);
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
      final updated = await api.markOrderPaid(widget.order.id);
      await ref.read(localDbProvider).upsertOrderFromHost(updated);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${widget.order.displayId}: marked paid — moved to Sales'),
        ),
      );
    } catch (e) {
      final missing = _isOrderMissingOnHost(e);
      if (missing) {
        try {
          await ref.read(localDbProvider).deleteOrderLocally(widget.order.id);
        } catch (_) {}
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            missing
                ? '${widget.order.displayId} is not on the host (removed from booth). '
                    'Fully restart TillSync if Mark paid keeps failing.'
                : 'Could not mark paid: $e',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final currency = widget.currency;
    final created = DateTime.tryParse(order.createdAt)?.toLocal();
    final time = created == null ? '' : DateFormat.jm().format(created);
    final tableLabel = order.tableNumber?.isNotEmpty == true
        ? order.tableNumber!
        : '';
    final who = order.isOnline
        ? (order.note ?? '')
        : (order.placedByName ?? '');
    final symbol = Money.symbols[currency] ?? currency;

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
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  order.displayId,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                Text(
                  order.orderType.label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    color: TillColors.ink,
                  ),
                ),
                Text(
                  order.isOnline ? '(Online)' : '(Tablet)',
                  style: TextStyle(
                    color: order.isOnline
                        ? const Color(0xFF047857)
                        : TillColors.primary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
                if (widget.showMarkPaid)
                  const Text(
                    'Unpaid',
                    style: TextStyle(
                      color: Color(0xFFB45309),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  )
                else if (widget.billPrinted)
                  const Text(
                    'Bill printed',
                    style: TextStyle(
                      color: Color(0xFF047857),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                Text(
                  order.isCancelled ? 'Cancelled · $time' : time,
                  style: TextStyle(
                    color: order.isCancelled
                        ? TillColors.danger
                        : TillColors.muted,
                    fontSize: 12,
                    fontWeight: order.isCancelled
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              [
                if (tableLabel.isNotEmpty) tableLabel,
                if (who.isNotEmpty) who,
              ].join(' · '),
              style: const TextStyle(color: TillColors.muted, fontSize: 12),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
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
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    Money.format(order.totalCents, currency),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                  if (widget.showChargeField && widget.onEdit != null)
                    TextButton.icon(
                      onPressed: _busy ? null : widget.onEdit,
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('Edit order'),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                    ),
                ],
              ),
            ],
            if (widget.showChargeField) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 36,
                      child: TextField(
                        controller: _charge,
                        enabled: !_busy,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                        ],
                        style: const TextStyle(fontSize: 13),
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) {
                          if (!_busy) _applyAndPrint();
                        },
                        decoration: InputDecoration(
                          labelText: '$_chargeLabel chg',
                          hintText: '0',
                          prefixText: '$symbol ',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 36,
                    child: FilledButton(
                      onPressed: _busy ? null : _applyAndPrint,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        visualDensity: VisualDensity.compact,
                      ),
                      child: _busy
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              widget.billPrinted ? 'Reprint' : 'Print bill',
                              style: const TextStyle(fontSize: 12),
                            ),
                    ),
                  ),
                ],
              ),
            ] else ...[
              if (order.serviceChargeCents > 0) ...[
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '${order.orderType == OrderType.delivery ? 'Delivery' : 'Service'}: ${Money.format(order.serviceChargeCents, currency)}',
                    style: const TextStyle(
                      color: TillColors.muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              if (widget.showMarkPaid) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: SizedBox(
                    height: 34,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _markPaid,
                      icon: _busy
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.payments_outlined, size: 16),
                      label: const Text('Mark paid'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF047857),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        visualDensity: VisualDensity.compact,
                        textStyle: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
