import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/api/api_client.dart';
import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../ui/theme/app_colors.dart';
import '../../ui/widgets/money_text.dart';
import '../../ui/widgets/page_header.dart';
import '../../ui/widgets/segmented_tabs.dart';

enum _SalesFilter { today, week, month, custom }

class SalesScreen extends ConsumerStatefulWidget {
  const SalesScreen({super.key});

  @override
  ConsumerState<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends ConsumerState<SalesScreen> {
  _SalesFilter _filter = _SalesFilter.today;
  late DateTime _day;
  DateTimeRange? _customRange;
  List<Order> _orders = const [];
  int _openCount = 0;
  int _unpaidCount = 0;
  bool _loading = true;
  String? _error;

  static final _ymd = DateFormat('yyyy-MM-dd');
  static final _dayLabel = DateFormat('EEE d MMM');
  static final _rangeLabel = DateFormat('d MMM yyyy');
  static final _timeLabel = DateFormat('h:mm a');

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _day = DateTime(now.year, now.month, now.day);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  DateTime _mondayOf(DateTime d) {
    final day = DateTime(d.year, d.month, d.day);
    return day.subtract(Duration(days: day.weekday - DateTime.monday));
  }

  DateTimeRange get _activeRange {
    switch (_filter) {
      case _SalesFilter.today:
        return DateTimeRange(start: _day, end: _day);
      case _SalesFilter.week:
        final start = _mondayOf(_day);
        return DateTimeRange(start: start, end: start.add(const Duration(days: 6)));
      case _SalesFilter.month:
        final start = DateTime(_day.year, _day.month, 1);
        final end = DateTime(_day.year, _day.month + 1, 0);
        return DateTimeRange(start: start, end: end);
      case _SalesFilter.custom:
        return _customRange ?? DateTimeRange(start: _day, end: _day);
    }
  }

  String get _periodFootnote {
    final range = _activeRange;
    switch (_filter) {
      case _SalesFilter.today:
        return _dayLabel.format(range.start);
      case _SalesFilter.week:
        return '${_rangeLabel.format(range.start)} – ${_rangeLabel.format(range.end)}';
      case _SalesFilter.month:
        return DateFormat('MMMM yyyy').format(range.start);
      case _SalesFilter.custom:
        if (range.start == range.end) return _dayLabel.format(range.start);
        return '${_rangeLabel.format(range.start)} – ${_rangeLabel.format(range.end)}';
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final session = ref.read(sessionProvider);
      final api = ref.read(apiClientProvider);
      final host = session.hostBaseUrl;
      if (host == null || host.isEmpty) {
        throw StateError('No host configured. Open Change host and connect.');
      }
      api.setBaseUrl(host);
      final userId = session.userId;
      final role = session.role;
      if (userId == null || role == null) {
        throw StateError('Sign in again to load sales.');
      }
      api.setAuth(userId: userId, role: role.name);

      final range = _activeRange;
      final orders = _filter == _SalesFilter.today
          ? await api.fetchOrders()
          : await api.fetchOrders(
              from: _ymd.format(range.start),
              to: _ymd.format(range.end),
            );
      final open = orders.where((o) => !o.isCancelled && !o.isPaid && !o.isBillPrinted).length;
      final unpaid = orders.where((o) => !o.isCancelled && !o.isPaid && o.isBillPrinted).length;
      final sales = orders.where((o) => o.isPaid && !o.isCancelled).toList()
        ..sort((a, b) {
          final ap = a.paidAt ?? a.createdAt;
          final bp = b.paidAt ?? b.createdAt;
          return bp.compareTo(ap);
        });
      if (!mounted) return;
      setState(() {
        _orders = sales;
        _openCount = open;
        _unpaidCount = unpaid;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DioException
            ? messageFromDio(e)
            : e is StateError
                ? e.message
                : 'Could not load sales: $e';
        _loading = false;
      });
    }
  }

  void _setFilter(_SalesFilter filter) {
    setState(() {
      _filter = filter;
      if (filter == _SalesFilter.today || filter == _SalesFilter.week || filter == _SalesFilter.month) {
        _day = _today;
      }
    });
    if (filter == _SalesFilter.custom) {
      _pickCustomRange();
      return;
    }
    _load();
  }

  Future<void> _pickCustomRange() async {
    final initial = _customRange ?? DateTimeRange(start: _today.subtract(const Duration(days: 6)), end: _today);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: _today,
      initialDateRange: initial,
      helpText: 'Select sales range',
    );
    if (picked == null) {
      if (_customRange == null && _filter == _SalesFilter.custom) {
        setState(() => _filter = _SalesFilter.today);
        await _load();
      }
      return;
    }
    setState(() {
      _filter = _SalesFilter.custom;
      _customRange = DateTimeRange(
        start: DateTime(picked.start.year, picked.start.month, picked.start.day),
        end: DateTime(picked.end.year, picked.end.month, picked.end.day),
      );
    });
    await _load();
  }

  int get _saleTotalCents {
    var sum = 0;
    for (final o in _orders) {
      sum += o.totalCents;
    }
    return sum;
  }

  int get _chargesCents {
    var sum = 0;
    for (final o in _orders) {
      sum += o.serviceChargeCents;
    }
    return sum;
  }

  int get _itemsCents => _saleTotalCents - _chargesCents;

  int get _orderCount => _orders.length;

  int get _avgTicket => _orderCount == 0 ? 0 : (_saleTotalCents / _orderCount).round();

  String _typeLabel(Order order) {
    if (order.orderType == OrderType.dineIn && order.tableNumber?.isNotEmpty == true) {
      return '${order.orderType.label} · ${order.tableNumber}';
    }
    return order.orderType.label;
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Sales',
          subtitle: 'Paid orders only. Loaded from the counter host.',
          actions: [
            SegmentedTabs<_SalesFilter>(
              values: const [
                _SalesFilter.today,
                _SalesFilter.week,
                _SalesFilter.month,
                _SalesFilter.custom,
              ],
              labels: const ['Today', 'This week', 'This month', 'Custom range'],
              selected: _filter,
              onChanged: _setFilter,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final cards = [
                _KpiCard(
                  label: 'Paid sales',
                  value: Money.format(_saleTotalCents, currency),
                  footnote: _periodFootnote,
                  dark: true,
                ),
                _KpiCard(
                  label: 'Paid orders',
                  value: '$_orderCount',
                  footnote: '$_openCount still open, $_unpaidCount unpaid',
                ),
                _KpiCard(
                  label: 'Average ticket',
                  value: Money.format(_avgTicket, currency),
                  footnote: 'Per paid order',
                ),
                _KpiCard(
                  label: 'Service + delivery charges',
                  value: Money.format(_chargesCents, currency),
                  footnote: 'Included in paid sales',
                ),
              ];
              if (wide) {
                return Row(
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(width: 16),
                      Expanded(child: cards[i]),
                    ],
                  ],
                );
              }
              return Wrap(
                spacing: 16,
                runSpacing: 16,
                children: [
                  for (final c in cards)
                    SizedBox(width: (constraints.maxWidth - 16) / 2, child: c),
                ],
              );
            },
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
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Center(
                            child: Text(
                              _error!,
                              style: const TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                            ),
                          )
                        : _orders.isEmpty
                            ? const Center(
                                child: Text(
                                  'No paid orders in this period',
                                  style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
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
                                          const _SalesHeader(),
                                          Expanded(
                                            child: ListView.builder(
                                              itemCount: _orders.length,
                                              itemBuilder: (context, i) {
                                                final order = _orders[i];
                                                final paidAt = DateTime.tryParse(order.paidAt ?? order.createdAt)?.toLocal();
                                                final itemsCents = order.totalCents - order.serviceChargeCents;
                                                return _SalesRow(
                                                  orderId: order.displayId,
                                                  paidAt: paidAt == null ? '—' : _timeLabel.format(paidAt),
                                                  type: _typeLabel(order),
                                                  paidBy: order.placedByName?.isNotEmpty == true
                                                      ? order.placedByName!
                                                      : '—',
                                                  itemsCents: itemsCents,
                                                  chargesCents: order.serviceChargeCents,
                                                  totalCents: order.totalCents,
                                                  currency: currency,
                                                );
                                              },
                                            ),
                                          ),
                                          _SalesFooter(
                                            orderCount: _orderCount,
                                            itemsCents: _itemsCents,
                                            chargesCents: _chargesCents,
                                            totalCents: _saleTotalCents,
                                            currency: currency,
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

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.label,
    required this.value,
    required this.footnote,
    this.dark = false,
  });

  final String label;
  final String value;
  final String footnote;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: dark ? AppColors.text : AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: dark ? AppColors.text : AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              color: dark ? AppColors.surface.withValues(alpha: 0.72) : AppColors.textSubtle,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 26,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.26,
              color: dark ? AppColors.surface : AppColors.text,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            footnote,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              color: dark ? AppColors.surface.withValues(alpha: 0.72) : AppColors.textSubtle,
            ),
          ),
        ],
      ),
    );
  }
}

class _SalesHeader extends StatelessWidget {
  const _SalesHeader();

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
          Expanded(flex: 2, child: Text('Paid at', style: style)),
          Expanded(flex: 3, child: Text('Type', style: style)),
          Expanded(flex: 2, child: Text('Marked paid by', style: style)),
          Expanded(
            flex: 2,
            child: Align(alignment: Alignment.centerRight, child: Text('Items', style: style)),
          ),
          Expanded(
            flex: 2,
            child: Align(alignment: Alignment.centerRight, child: Text('Charges', style: style)),
          ),
          Expanded(
            flex: 2,
            child: Align(alignment: Alignment.centerRight, child: Text('Total', style: style)),
          ),
        ],
      ),
    );
  }
}

class _SalesRow extends StatelessWidget {
  const _SalesRow({
    required this.orderId,
    required this.paidAt,
    required this.type,
    required this.paidBy,
    required this.itemsCents,
    required this.chargesCents,
    required this.totalCents,
    required this.currency,
  });

  final String orderId;
  final String paidAt;
  final String type;
  final String paidBy;
  final int itemsCents;
  final int chargesCents;
  final int totalCents;
  final String currency;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              orderId,
              style: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              paidAt,
              style: const TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppColors.textMuted),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(type, style: const TextStyle(fontFamily: 'Inter', fontSize: 14)),
          ),
          Expanded(
            flex: 2,
            child: Text(paidBy, style: const TextStyle(fontFamily: 'Inter', fontSize: 14)),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: MoneyText(itemsCents, currency: currency, fontSize: 14, fontWeight: FontWeight.w400),
            ),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: MoneyText(
                chargesCents,
                currency: currency,
                fontSize: 14,
                fontWeight: FontWeight.w400,
                color: AppColors.textSubtle,
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: MoneyText(totalCents, currency: currency, fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _SalesFooter extends StatelessWidget {
  const _SalesFooter({
    required this.orderCount,
    required this.itemsCents,
    required this.chargesCents,
    required this.totalCents,
    required this.currency,
  });

  final int orderCount;
  final int itemsCents;
  final int chargesCents;
  final int totalCents;
  final String currency;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.background,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          Expanded(
            flex: 9,
            child: Text(
              'Total · $orderCount order${orderCount == 1 ? '' : 's'}',
              style: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: MoneyText(itemsCents, currency: currency, fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: MoneyText(chargesCents, currency: currency, fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: MoneyText(totalCents, currency: currency, fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
