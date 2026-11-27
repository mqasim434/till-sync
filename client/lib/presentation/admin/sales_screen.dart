import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/api/api_client.dart';
import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';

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
  bool _loading = true;
  String? _error;

  static final _ymd = DateFormat('yyyy-MM-dd');
  static final _dayLabel = DateFormat('EEE, d MMM yyyy');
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

  String get _periodTitle {
    final range = _activeRange;
    switch (_filter) {
      case _SalesFilter.today:
        if (range.start == _today) return 'Today · ${_dayLabel.format(range.start)}';
        return _dayLabel.format(range.start);
      case _SalesFilter.week:
        return 'Week · ${_rangeLabel.format(range.start)} – ${_rangeLabel.format(range.end)}';
      case _SalesFilter.month:
        return DateFormat('MMMM yyyy').format(range.start);
      case _SalesFilter.custom:
        if (range.start == range.end) return _dayLabel.format(range.start);
        return '${_rangeLabel.format(range.start)} – ${_rangeLabel.format(range.end)}';
    }
  }

  bool get _canGoNext {
    if (_filter == _SalesFilter.custom) return false;
    final range = _activeRange;
    return range.end.isBefore(_today);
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
      final orders = await api.fetchOrders(
        from: _ymd.format(range.start),
        to: _ymd.format(range.end),
      );
      // Sales = paid only. Cancelled / unpaid never count.
      final sales = orders.where((o) => o.isPaid && !o.isCancelled).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (!mounted) return;
      setState(() {
        _orders = sales;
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

  void _shift(int direction) {
    if (_filter == _SalesFilter.custom) return;
    setState(() {
      switch (_filter) {
        case _SalesFilter.today:
          _day = _day.add(Duration(days: direction));
        case _SalesFilter.week:
          _day = _day.add(Duration(days: 7 * direction));
        case _SalesFilter.month:
          _day = DateTime(_day.year, _day.month + direction, 1);
        case _SalesFilter.custom:
          break;
      }
      final today = _today;
      if (_day.isAfter(today)) _day = today;
    });
    _load();
  }

  int get _saleTotalCents {
    var sum = 0;
    for (final o in _orders) {
      if (o.isCancelled) continue;
      sum += o.totalCents;
    }
    return sum;
  }

  int get _orderCount => _orders.where((o) => !o.isCancelled).length;

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Sales',
                  style: TextStyle(fontSize: 36, fontWeight: FontWeight.w700, letterSpacing: -0.72),
                ),
              ),
              _seg('Today', _filter == _SalesFilter.today, () => _setFilter(_SalesFilter.today)),
              _seg('This week', _filter == _SalesFilter.week, () => _setFilter(_SalesFilter.week)),
              _seg('This month', _filter == _SalesFilter.month, () => _setFilter(_SalesFilter.month)),
              _seg(
                'Custom',
                _filter == _SalesFilter.custom,
                () => _setFilter(_SalesFilter.custom),
                icon: Icons.date_range_outlined,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Row(
                children: [
                  if (_filter != _SalesFilter.custom)
                    IconButton(
                      tooltip: 'Previous',
                      onPressed: () => _shift(-1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _periodTitle,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _loading
                              ? 'Loading…'
                              : '$_orderCount order${_orderCount == 1 ? '' : 's'} · cancelled excluded',
                          style: const TextStyle(color: TillColors.muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  if (_filter != _SalesFilter.custom)
                    IconButton(
                      tooltip: 'Next',
                      onPressed: _canGoNext ? () => _shift(1) : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  if (_filter == _SalesFilter.custom)
                    TextButton.icon(
                      onPressed: _pickCustomRange,
                      icon: const Icon(Icons.edit_calendar_outlined, size: 18),
                      label: const Text('Change range'),
                    ),
                  const SizedBox(width: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    decoration: BoxDecoration(
                      color: TillColors.primarySoft.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: TillColors.primary.withValues(alpha: 0.25)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text(
                          'TOTAL SALE',
                          style: TextStyle(
                            color: TillColors.muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          Money.format(_saleTotalCents, currency),
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: TillColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(child: Text(_error!, style: const TextStyle(color: TillColors.muted)))
                      : _orders.isEmpty
                          ? const Center(
                              child: Text('No orders in this period', style: TextStyle(color: TillColors.muted)),
                            )
                          : LayoutBuilder(
                              builder: (context, constraints) {
                                return SingleChildScrollView(
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(minWidth: constraints.maxWidth),
                                      child: DataTable(
                                        headingRowColor: WidgetStateProperty.all(TillColors.headerFill),
                                        columns: const [
                                          DataColumn(label: Text('Order')),
                                          DataColumn(label: Text('Time')),
                                          DataColumn(label: Text('Type')),
                                          DataColumn(label: Text('Table')),
                                          DataColumn(label: Text('Staff')),
                                          DataColumn(label: Text('Items')),
                                          DataColumn(label: Text('Status')),
                                          DataColumn(label: Text('Total'), numeric: true),
                                        ],
                                        rows: [
                                          for (final order in _orders) _row(order, currency),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
            ),
          ),
        ],
      ),
    );
  }

  DataRow _row(Order order, String currency) {
    final created = DateTime.tryParse(order.createdAt)?.toLocal();
    final itemCount = order.items.fold<int>(0, (n, i) => n + i.qty);
    final muted = order.isCancelled;
    TextStyle style({bool bold = false}) => TextStyle(
          color: muted ? TillColors.muted : TillColors.text,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          decoration: muted ? TextDecoration.lineThrough : null,
        );

    return DataRow(
      cells: [
        DataCell(Text(order.displayId, style: style(bold: true))),
        DataCell(Text(created == null ? '—' : _timeLabel.format(created), style: style())),
        DataCell(Text(order.orderType.label, style: style())),
        DataCell(Text(order.tableNumber?.isNotEmpty == true ? order.tableNumber! : '—', style: style())),
        DataCell(Text(order.placedByName?.isNotEmpty == true ? order.placedByName! : '—', style: style())),
        DataCell(Text('$itemCount', style: style())),
        DataCell(_statusChip(order)),
        DataCell(Text(Money.format(order.totalCents, currency), style: style(bold: true))),
      ],
    );
  }

  Widget _statusChip(Order order) {
    final label = order.isCancelled
        ? 'Cancelled'
        : order.isBillPrinted
            ? 'Printed'
            : order.status;
    final color = order.isCancelled
        ? TillColors.danger
        : order.isBillPrinted
            ? TillColors.success
            : TillColors.amber;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12),
      ),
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
