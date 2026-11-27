import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/api/api_client.dart';
import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';

class DailyReportScreen extends ConsumerStatefulWidget {
  const DailyReportScreen({super.key});

  @override
  ConsumerState<DailyReportScreen> createState() => _DailyReportScreenState();
}

class _DailyReportScreenState extends ConsumerState<DailyReportScreen> {
  late DateTime _day;
  DailyReport? _report;
  bool _loading = true;
  String? _error;

  static final _ymd = DateFormat('yyyy-MM-dd');
  static final _pretty = DateFormat('EEEE, d MMMM yyyy');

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
        throw StateError('Sign in again to load the daily report.');
      }
      api.setAuth(userId: userId, role: role.name);

      final report = await api.fetchDailyReport(date: _ymd.format(_day));
      if (!mounted) return;
      setState(() {
        _report = report;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DioException
            ? messageFromDio(e)
            : e is ApiException
                ? e.message
                : e is StateError
                    ? e.message
                    : 'Could not load daily report: $e';
        _loading = false;
      });
    }
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2020),
      lastDate: _today,
      helpText: 'Select report day',
    );
    if (picked == null) return;
    setState(() => _day = DateTime(picked.year, picked.month, picked.day));
    await _load();
  }

  void _shiftDay(int delta) {
    final next = _day.add(Duration(days: delta));
    if (next.isAfter(_today)) return;
    setState(() => _day = next);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    final report = _report;
    final isToday = _day == _today;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFF7F9FB),
            Color(0xFFEEF3FA),
            Color(0xFFF7F9FB),
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isToday ? 'Daily Report' : 'Daily Report',
                        style: const TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.8,
                          color: TillColors.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _pretty.format(_day),
                        style: const TextStyle(
                          color: TillColors.muted,
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                _DayNav(
                  canNext: _day.isBefore(_today),
                  onPrev: () => _shiftDay(-1),
                  onNext: () => _shiftDay(1),
                  onPick: _pickDay,
                  onToday: isToday
                      ? null
                      : () {
                          setState(() => _day = _today);
                          _load();
                        },
                  onRefresh: _load,
                ),
              ],
            ),
            const SizedBox(height: 22),
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_outlined, size: 42, color: TillColors.muted),
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: TillColors.danger, height: 1.4),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(onPressed: _load, child: const Text('Retry')),
                      ],
                    ),
                  ),
                ),
              )
            else if (report != null)
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _HeroSaleCard(
                        totalCents: report.totalSaleCents,
                        orderCount: report.orderCount,
                        itemQty: report.totalQty,
                        currency: currency,
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: _MetricTile(
                              label: 'Service charges',
                              value: Money.format(report.serviceChargeCents, currency),
                              icon: Icons.room_service_outlined,
                              accent: const Color(0xFF0F766E),
                              soft: const Color(0xFFCCFBF1),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _MetricTile(
                              label: 'Delivery charges',
                              value: Money.format(report.deliveryChargeCents, currency),
                              icon: Icons.delivery_dining_outlined,
                              accent: const Color(0xFFB45309),
                              soft: const Color(0xFFFEF3C7),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _MetricTile(
                              label: 'Items subtotal',
                              value: Money.format(report.itemsSubtotalCents, currency),
                              icon: Icons.shopping_bag_outlined,
                              accent: TillColors.primary,
                              soft: const Color(0xFFDBEAFE),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      _ProductsPanel(report: report, currency: currency),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DayNav extends StatelessWidget {
  const _DayNav({
    required this.canNext,
    required this.onPrev,
    required this.onNext,
    required this.onPick,
    required this.onRefresh,
    this.onToday,
  });

  final bool canNext;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onPick;
  final VoidCallback onRefresh;
  final VoidCallback? onToday;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.end,
      children: [
        if (onToday != null)
          OutlinedButton(
            onPressed: onToday,
            child: const Text('Today'),
          ),
        IconButton.filledTonal(
          onPressed: onPrev,
          tooltip: 'Previous day',
          icon: const Icon(Icons.chevron_left),
        ),
        FilledButton.tonalIcon(
          onPressed: onPick,
          icon: const Icon(Icons.calendar_month_outlined, size: 18),
          label: const Text('Pick date'),
        ),
        IconButton.filledTonal(
          onPressed: canNext ? onNext : null,
          tooltip: 'Next day',
          icon: const Icon(Icons.chevron_right),
        ),
        IconButton.filledTonal(
          onPressed: onRefresh,
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh),
        ),
      ],
    );
  }
}

class _HeroSaleCard extends StatelessWidget {
  const _HeroSaleCard({
    required this.totalCents,
    required this.orderCount,
    required this.itemQty,
    required this.currency,
  });

  final int totalCents;
  final int orderCount;
  final int itemQty;
  final String currency;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(28, 26, 28, 26),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF0B1F44),
            Color(0xFF123A7A),
            Color(0xFF1D4ED8),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1D4ED8).withValues(alpha: 0.28),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'TOTAL SALE',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  Money.format(totalCents, currency),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 48,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.2,
                    height: 1.05,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Paid orders only · end-of-day snapshot',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          _HeroStat(label: 'Orders', value: '$orderCount'),
          const SizedBox(width: 10),
          _HeroStat(label: 'Items sold', value: '$itemQty'),
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 118,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.7),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
    required this.soft,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;
  final Color soft;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: TillColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5EAF1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: soft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: accent, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: TillColors.muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: TextStyle(
                    color: accent,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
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

class _ProductsPanel extends StatelessWidget {
  const _ProductsPanel({required this.report, required this.currency});

  final DailyReport report;
  final String currency;

  @override
  Widget build(BuildContext context) {
    // Always Z→A by display label so order is correct even if the host returns qty order.
    final products = [...report.products]
      ..sort((a, b) => b.displayName.toLowerCase().compareTo(a.displayName.toLowerCase()));
    final maxQty = products.isEmpty
        ? 1
        : products.map((p) => p.qtySold).reduce((a, b) => a > b ? a : b);

    return Container(
      decoration: BoxDecoration(
        color: TillColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE5EAF1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 12),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Products sold',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                Text(
                  '${products.length} lines',
                  style: const TextStyle(
                    color: TillColors.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE8EDF3)),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 8),
            child: Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Text(
                    'PRODUCT',
                    style: TextStyle(
                      color: TillColors.muted.withValues(alpha: 0.9),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                SizedBox(
                  width: 88,
                  child: Text(
                    'QTY',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: TillColors.muted.withValues(alpha: 0.9),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: Text(
                    'AMOUNT',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: TillColors.muted.withValues(alpha: 0.9),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (products.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(22, 28, 22, 32),
              child: Text(
                'No paid sales for this day yet.',
                textAlign: TextAlign.center,
                style: TextStyle(color: TillColors.muted, fontSize: 15),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var index = 0; index < products.length; index++) ...[
                    if (index > 0) const SizedBox(height: 6),
                    _ProductRow(
                      product: products[index],
                      index: index,
                      maxQty: maxQty,
                      currency: currency,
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

class _ProductRow extends StatelessWidget {
  const _ProductRow({
    required this.product,
    required this.index,
    required this.maxQty,
    required this.currency,
  });

  final DailyReportProduct product;
  final int index;
  final int maxQty;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final bar = maxQty <= 0 ? 0.0 : product.qtySold / maxQty;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: index.isEven ? const Color(0xFFF8FAFC) : Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.displayName,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: bar.clamp(0.04, 1.0),
                    minHeight: 5,
                    backgroundColor: const Color(0xFFE8EEF7),
                    color: TillColors.primaryBright,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 88,
            child: Text(
              '${product.qtySold}',
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 18,
                color: TillColors.ink,
              ),
            ),
          ),
          SizedBox(
            width: 120,
            child: Text(
              Money.format(product.revenueCents, currency),
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: TillColors.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
