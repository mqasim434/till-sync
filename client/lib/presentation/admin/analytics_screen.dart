import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/api/api_client.dart';
import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';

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

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Performance Dashboard', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w700, letterSpacing: -0.72)),
              ),
              _seg('Last 7 Days', _rangeDays == 7, () {
                setState(() => _rangeDays = 7);
                _load();
              }),
              _seg('30 Days', _rangeDays == 30, () {
                setState(() => _rangeDays = 30);
                _load();
              }),
              _seg('This Year', _rangeDays == 365, () {
                setState(() => _rangeDays = 365);
                _load();
              }),
            ],
          ),
          const SizedBox(height: 24),
          if (_loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Expanded(child: Center(child: Text(_error!, style: const TextStyle(color: TillColors.muted))))
          else
            Expanded(child: _dashboard(_data!)),
        ],
      ),
    );
  }

  Widget _dashboard(AnalyticsSummary data) {
    final currency = ref.watch(currencyProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        final twoCol = constraints.maxWidth >= 900;
        final stats = Row(
          children: [
            Expanded(child: _statCard('TOTAL REVENUE', Money.format(data.totalRevenueCents, currency), Icons.payments_outlined, TillColors.primary)),
            const SizedBox(width: 16),
            Expanded(child: _statCard('TOTAL ORDERS', '${data.orderCount}', Icons.receipt_long_outlined, TillColors.muted)),
          ],
        );
        final charts = twoCol
            ? Row(
                children: [
                  Expanded(child: _lineCard(data)),
                  const SizedBox(width: 16),
                  Expanded(child: _barCard(data)),
                ],
              )
            : Column(
                children: [
                  SizedBox(height: 280, child: _lineCard(data)),
                  const SizedBox(height: 16),
                  SizedBox(height: 280, child: _barCard(data)),
                ],
              );
        return Column(
          children: [
            stats,
            const SizedBox(height: 16),
            Expanded(child: charts),
          ],
        );
      },
    );
  }

  Widget _statCard(String label, String value, IconData icon, Color iconColor) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(color: TillColors.muted, fontSize: 12, letterSpacing: 0.6, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Text(value, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: iconColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
              child: Icon(icon, color: iconColor),
            ),
          ],
        ),
      ),
    );
  }

  Widget _lineCard(AnalyticsSummary data) {
    final spots = <FlSpot>[];
    for (var i = 0; i < data.revenueByDay.length; i++) {
      spots.add(FlSpot(i.toDouble(), data.revenueByDay[i].revenueCents / 100));
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Revenue by Day', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 16),
            Expanded(
              child: spots.isEmpty
                  ? const Center(child: Text('No revenue in this range', style: TextStyle(color: TillColors.muted)))
                  : LineChart(
                      LineChartData(
                        gridData: const FlGridData(show: true, drawVerticalLine: false),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              getTitlesWidget: (v, meta) {
                                final i = v.round();
                                if (i < 0 || i >= data.revenueByDay.length) return const SizedBox.shrink();
                                final day = data.revenueByDay[i].day;
                                return Text(day.substring(5), style: const TextStyle(fontSize: 10, color: TillColors.muted));
                              },
                            ),
                          ),
                        ),
                        lineBarsData: [
                          LineChartBarData(
                            spots: spots,
                            color: TillColors.primarySoft,
                            barWidth: 3,
                            isCurved: true,
                            dotData: const FlDotData(show: true),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _barCard(AnalyticsSummary data) {
    final maxQty = data.topProducts.isEmpty ? 1 : data.topProducts.first.qtySold.toDouble();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Top Selling Products', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 16),
            Expanded(
              child: data.topProducts.isEmpty
                  ? const Center(child: Text('No sales yet', style: TextStyle(color: TillColors.muted)))
                  : ListView.separated(
                      itemCount: data.topProducts.length.clamp(0, 5),
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, i) {
                        final p = data.topProducts[i];
                        final t = (p.qtySold / maxQty).clamp(0.15, 1.0);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: t,
                                minHeight: 10,
                                color: Color.lerp(const Color(0xFFBFDBFE), TillColors.primary, 1 - (i / 5)) ?? TillColors.primary,
                                backgroundColor: const Color(0xFFE6E8EA),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _seg(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Material(
        color: selected ? Colors.white : Colors.transparent,
        elevation: selected ? 1 : 0,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0x80C6C6CD)),
            ),
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          ),
        ),
      ),
    );
  }
}
