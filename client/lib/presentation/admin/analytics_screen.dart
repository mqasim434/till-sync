import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/api/api_client.dart';
import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../ui/theme/app_colors.dart';
import '../../ui/widgets/money_text.dart';
import '../../ui/widgets/segmented_tabs.dart';

class AnalyticsScreen extends ConsumerStatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends ConsumerState<AnalyticsScreen> {
  int _rangeDays = 7;
  AnalyticsSummary? _data;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final to = DateTime.now();
    final from = to.subtract(Duration(days: _rangeDays - 1));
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
        throw StateError('Sign in again to load analytics.');
      }
      api.setAuth(userId: userId, role: role.name);

      final summary = await api.fetchAnalytics(
        from: DateFormat('yyyy-MM-dd').format(from),
        to: DateFormat('yyyy-MM-dd').format(to),
      );
      if (!mounted) return;
      setState(() {
        _data = summary;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DioException
            ? messageFromDio(e)
            : e is StateError
                ? e.message
                : 'Could not load analytics: $e';
        _loading = false;
      });
    }
  }

  DayRevenue? _bestDay(AnalyticsSummary data) {
    if (data.revenueByDay.isEmpty) return null;
    return data.revenueByDay.reduce(
      (a, b) => a.revenueCents >= b.revenueCents ? a : b,
    );
  }

  String _bestDayLabel(DayRevenue? day) {
    if (day == null) return '—';
    final parsed = DateTime.tryParse(day.day);
    if (parsed == null) return day.day;
    return DateFormat('EEE d MMM').format(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    final data = _data;
    final best = data == null ? null : _bestDay(data);
    final avgTicket = data == null || data.orderCount == 0
        ? 0
        : (data.totalRevenueCents / data.orderCount).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Analytics',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
              ),
              SegmentedTabs<int>(
                values: const [7, 30, 365],
                labels: const ['7 days', '30 days', '365 days'],
                selected: _rangeDays,
                onChanged: (v) {
                  setState(() => _rangeDays = v);
                  _load();
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_loading)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (_error != null)
          Expanded(
            child: Center(
              child: Text(
                _error!,
                style: const TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
              ),
            ),
          )
        else if (data != null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cards = [
                  _StatCard(label: 'Revenue', child: MoneyText(data.totalRevenueCents, currency: currency, fontSize: 24, fontWeight: FontWeight.w700)),
                  _StatCard(
                    label: 'Paid orders',
                    child: Text(
                      '${data.orderCount}',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  _StatCard(label: 'Average ticket', child: MoneyText(avgTicket, currency: currency, fontSize: 24, fontWeight: FontWeight.w700)),
                  _StatCard(
                    label: 'Best day',
                    child: Text(
                      _bestDayLabel(best),
                      style: const TextStyle(fontFamily: 'Inter', fontSize: 24, fontWeight: FontWeight.w700),
                    ),
                  ),
                ];
                if (constraints.maxWidth >= 900) {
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
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final chart = _RevenueChart(data: data, currency: currency, best: best);
                  final top = _TopProductsCard(data: data, currency: currency);
                  if (constraints.maxWidth < 900) {
                    return ListView(
                      children: [
                        SizedBox(height: 360, child: chart),
                        const SizedBox(height: 16),
                        SizedBox(height: 360, child: top),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 3, child: chart),
                      const SizedBox(width: 16),
                      Expanded(flex: 2, child: top),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.textSubtle),
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

class _RevenueChart extends StatelessWidget {
  const _RevenueChart({
    required this.data,
    required this.currency,
    required this.best,
  });

  final AnalyticsSummary data;
  final String currency;
  final DayRevenue? best;

  @override
  Widget build(BuildContext context) {
    final days = data.revenueByDay;
    final maxCents = days.isEmpty
        ? 1
        : days.map((d) => d.revenueCents).reduce((a, b) => a > b ? a : b).clamp(1, 1 << 62);
    final peakLabel = best == null ? null : Money.format(best!.revenueCents, currency);
    final weekdayAvg = () {
      if (days.isEmpty) return 0;
      final sum = days.fold<int>(0, (s, d) => s + d.revenueCents);
      return (sum / days.length).round();
    }();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              const Text(
                'Revenue per day',
                style: TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 10),
              const Text(
                'Paid orders',
                style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.textSubtle),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: days.isEmpty
                ? const Center(
                    child: Text(
                      'No revenue in this range',
                      style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                    ),
                  )
                : BarChart(
                    BarChartData(
                      alignment: BarChartAlignment.spaceAround,
                      maxY: maxCents / 100 * 1.05,
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        getDrawingHorizontalLine: (v) => FlLine(
                          color: v == 0 ? AppColors.borderStrong : AppColors.border,
                          strokeWidth: 1,
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 44,
                            getTitlesWidget: (v, meta) {
                              if (v == meta.max || v < 0) return const SizedBox.shrink();
                              final k = v >= 1000 ? '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)}k' : v.toInt().toString();
                              return Text(
                                k,
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 12,
                                  color: AppColors.textSubtle,
                                ),
                              );
                            },
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (v, meta) {
                              final i = v.round();
                              if (i < 0 || i >= days.length) return const SizedBox.shrink();
                              final parsed = DateTime.tryParse(days[i].day);
                              final label = parsed == null
                                  ? days[i].day
                                  : DateFormat('E').format(parsed);
                              final isBest = best != null && days[i].day == best!.day;
                              return Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 12,
                                    fontWeight: isBest ? FontWeight.w600 : FontWeight.w400,
                                    color: isBest ? AppColors.text : AppColors.textSubtle,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      barGroups: [
                        for (var i = 0; i < days.length; i++)
                          BarChartGroupData(
                            x: i,
                            barRods: [
                              BarChartRodData(
                                toY: days[i].revenueCents / 100,
                                width: days.length > 14 ? 10 : 28,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                                color: best != null && days[i].day == best!.day
                                    ? AppColors.primary
                                    : AppColors.primary.withValues(alpha: 0.35),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
          ),
          if (peakLabel != null) ...[
            const SizedBox(height: 12),
            Text.rich(
              TextSpan(
                style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.textMuted),
                children: [
                  TextSpan(text: '${_bestName(best)} peaked at '),
                  TextSpan(
                    text: peakLabel,
                    style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.text),
                  ),
                  TextSpan(text: '. Average ${Money.format(weekdayAvg, currency)}.'),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _bestName(DayRevenue? day) {
    if (day == null) return 'Best day';
    final parsed = DateTime.tryParse(day.day);
    if (parsed == null) return 'Best day';
    return DateFormat('EEEE').format(parsed);
  }
}

class _TopProductsCard extends StatelessWidget {
  const _TopProductsCard({required this.data, required this.currency});

  final AnalyticsSummary data;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final products = data.topProducts.take(5).toList();
    final maxRevenue = products.isEmpty
        ? 1
        : products.map((p) => p.revenueCents).reduce((a, b) => a > b ? a : b).clamp(1, 1 << 62);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Top selling products',
            style: TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: products.isEmpty
                ? const Center(
                    child: Text(
                      'No sales yet',
                      style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                    ),
                  )
                : ListView.separated(
                    itemCount: products.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 14),
                    itemBuilder: (context, i) {
                      final p = products[i];
                      final share = (p.revenueCents / maxRevenue).clamp(0.05, 1.0);
                      return Row(
                        children: [
                          SizedBox(
                            width: 20,
                            child: Text(
                              '${i + 1}',
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textSubtle,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.name,
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 6),
                                FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: share,
                                  child: Container(
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: AppColors.primary,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 96,
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: MoneyText(
                                p.revenueCents,
                                currency: currency,
                                fontSize: 14,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
