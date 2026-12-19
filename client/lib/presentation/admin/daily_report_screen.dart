import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/api/api_client.dart';
import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../ui/theme/app_colors.dart';
import '../../ui/widgets/money_text.dart';

enum _ProductSort { mostSold, nameZA, revenue }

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
  _ProductSort _sort = _ProductSort.mostSold;

  static final _ymd = DateFormat('yyyy-MM-dd');
  static final _pretty = DateFormat('EEE d MMM yyyy');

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
      await ref.read(businessDayProvider.notifier).refreshFromHost();

      final businessDay = ref.read(businessDayProvider);
      final selected = _ymd.format(_day);
      final report = await api.fetchDailyReport(
        date: selected == _ymd.format(_today) ? businessDay.current.dayKey : selected,
      );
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

  List<DailyReportProduct> _sortedProducts(DailyReport report) {
    final products = [...report.products];
    switch (_sort) {
      case _ProductSort.mostSold:
        products.sort((a, b) => b.qtySold.compareTo(a.qtySold));
      case _ProductSort.nameZA:
        products.sort((a, b) => b.displayName.toLowerCase().compareTo(a.displayName.toLowerCase()));
      case _ProductSort.revenue:
        products.sort((a, b) => b.revenueCents.compareTo(a.revenueCents));
    }
    return products;
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    final report = _report;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Daily report',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => _shiftDay(-1),
                tooltip: 'Previous day',
                style: IconButton.styleFrom(
                  minimumSize: const Size(40, 40),
                  side: const BorderSide(color: AppColors.borderStrong),
                  backgroundColor: AppColors.surface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.chevron_left, color: AppColors.text),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _pickDay,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  side: const BorderSide(color: AppColors.borderStrong),
                  foregroundColor: AppColors.text,
                  backgroundColor: AppColors.surface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: Text(
                  _pretty.format(_day),
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: _day.isBefore(_today) ? () => _shiftDay(1) : null,
                tooltip: 'Next day',
                style: IconButton.styleFrom(
                  minimumSize: const Size(40, 40),
                  side: const BorderSide(color: AppColors.borderStrong),
                  backgroundColor: AppColors.surface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.chevron_right, color: AppColors.text),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                onPressed: _loading ? null : _load,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  side: const BorderSide(color: AppColors.borderStrong),
                  foregroundColor: AppColors.text,
                  backgroundColor: AppColors.surface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text(
                  'Refresh',
                  style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontFamily: 'Inter', color: AppColors.danger),
                            ),
                            const SizedBox(height: 12),
                            FilledButton(onPressed: _load, child: const Text('Retry')),
                          ],
                        ),
                      )
                    : report == null
                        ? const SizedBox.shrink()
                        : LayoutBuilder(
                            builder: (context, constraints) {
                              final products = _sortedProducts(report);
                              final maxQty = products.isEmpty
                                  ? 1
                                  : products.map((p) => p.qtySold).reduce((a, b) => a > b ? a : b);
                              final summary = _SummaryCard(report: report, currency: currency);
                              final productsPanel = _ProductsSoldPanel(
                                products: products,
                                totalQty: report.totalQty,
                                maxQty: maxQty,
                                currency: currency,
                                sort: _sort,
                                onSortChanged: (s) => setState(() => _sort = s),
                              );
                              if (constraints.maxWidth < 800) {
                                return ListView(
                                  children: [
                                    summary,
                                    const SizedBox(height: 16),
                                    SizedBox(height: 480, child: productsPanel),
                                  ],
                                );
                              }
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  SizedBox(width: 340, child: summary),
                                  const SizedBox(width: 16),
                                  Expanded(child: productsPanel),
                                ],
                              );
                            },
                          ),
          ),
        ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.report, required this.currency});

  final DailyReport report;
  final String currency;

  @override
  Widget build(BuildContext context) {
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
            'Total sale',
            style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.textSubtle),
          ),
          const SizedBox(height: 4),
          MoneyText(
            report.totalSaleCents,
            currency: currency,
            fontSize: 34,
            fontWeight: FontWeight.w700,
          ),
          const SizedBox(height: 16),
          _row('Items subtotal', Money.format(report.itemsSubtotalCents, currency)),
          _row('Service charges', Money.format(report.serviceChargeCents, currency)),
          _row('Delivery charges', Money.format(report.deliveryChargeCents, currency)),
          _row('Paid orders', '${report.orderCount}', last: false),
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              'Only paid orders count. Unpaid bills from this day still sit in the Order booth.',
              style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSubtle),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool last = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: last ? null : const Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppColors.textMuted),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 14,
              color: AppColors.textMuted,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductsSoldPanel extends StatelessWidget {
  const _ProductsSoldPanel({
    required this.products,
    required this.totalQty,
    required this.maxQty,
    required this.currency,
    required this.sort,
    required this.onSortChanged,
  });

  final List<DailyReportProduct> products;
  final int totalQty;
  final int maxQty;
  final String currency;
  final _ProductSort sort;
  final ValueChanged<_ProductSort> onSortChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Products sold · $totalQty items',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Text(
                  'Sort',
                  style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.textMuted),
                ),
                const SizedBox(width: 8),
                Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.borderStrong),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<_ProductSort>(
                      value: sort,
                      style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.text),
                      items: const [
                        DropdownMenuItem(value: _ProductSort.mostSold, child: Text('Most sold')),
                        DropdownMenuItem(value: _ProductSort.nameZA, child: Text('Name Z to A')),
                        DropdownMenuItem(value: _ProductSort.revenue, child: Text('Revenue')),
                      ],
                      onChanged: (v) {
                        if (v != null) onSortChanged(v);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Container(
            color: AppColors.background,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: const Row(
              children: [
                Expanded(
                  flex: 14,
                  child: Text(
                    'Product',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSubtle,
                    ),
                  ),
                ),
                Expanded(
                  flex: 20,
                  child: Text(
                    'Share',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSubtle,
                    ),
                  ),
                ),
                SizedBox(
                  width: 48,
                  child: Text(
                    'Qty',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSubtle,
                    ),
                  ),
                ),
                SizedBox(
                  width: 96,
                  child: Text(
                    'Amount',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSubtle,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: products.isEmpty
                ? const Center(
                    child: Text(
                      'No paid sales for this day yet.',
                      style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                    ),
                  )
                : ListView.builder(
                    itemCount: products.length,
                    itemBuilder: (context, i) {
                      final p = products[i];
                      final share = maxQty <= 0 ? 0.0 : p.qtySold / maxQty;
                      final last = i == products.length - 1;
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                        decoration: BoxDecoration(
                          border: last ? null : const Border(bottom: BorderSide(color: AppColors.border)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 14,
                              child: Text(
                                p.displayName.replaceAll(' (', ' · ').replaceAll(')', ''),
                                style: const TextStyle(fontFamily: 'Inter', fontSize: 14),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Expanded(
                              flex: 20,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                child: LayoutBuilder(
                                  builder: (context, c) {
                                    return Align(
                                      alignment: Alignment.centerLeft,
                                      child: Container(
                                        height: 8,
                                        width: c.maxWidth * share.clamp(0.04, 1.0),
                                        decoration: BoxDecoration(
                                          color: AppColors.primary,
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 48,
                              child: Text(
                                '${p.qtySold}',
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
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
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
