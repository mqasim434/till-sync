import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/api/api_client.dart';
import '../../domain/models/models.dart';
import '../../domain/validation_limits.dart';
import '../../providers.dart';
import '../../ui/theme/app_colors.dart';
import '../../ui/widgets/money_text.dart';
import '../../ui/widgets/page_header.dart';
import '../../ui/widgets/segmented_tabs.dart';

enum _PeriodFilter { today, week, month, custom }

class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key});

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  _PeriodFilter _filter = _PeriodFilter.today;
  late DateTime _day;
  DateTimeRange? _customRange;
  PnlSummary? _pnl;
  List<ExpenseCategory> _categories = const [];
  bool _loading = true;
  String? _error;

  static final _ymd = DateFormat('yyyy-MM-dd');
  static final _dayLabel = DateFormat('EEE d MMM');
  static final _rangeLabel = DateFormat('d MMM yyyy');
  static final _whenLabel = DateFormat('d MMM · h:mm a');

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
      case _PeriodFilter.today:
        return DateTimeRange(start: _day, end: _day);
      case _PeriodFilter.week:
        final start = _mondayOf(_day);
        return DateTimeRange(start: start, end: start.add(const Duration(days: 6)));
      case _PeriodFilter.month:
        final start = DateTime(_day.year, _day.month, 1);
        final end = DateTime(_day.year, _day.month + 1, 0);
        return DateTimeRange(start: start, end: end);
      case _PeriodFilter.custom:
        return _customRange ?? DateTimeRange(start: _day, end: _day);
    }
  }

  String get _periodFootnote {
    final range = _activeRange;
    switch (_filter) {
      case _PeriodFilter.today:
        return _dayLabel.format(range.start);
      case _PeriodFilter.week:
        return '${_rangeLabel.format(range.start)} – ${_rangeLabel.format(range.end)}';
      case _PeriodFilter.month:
        return DateFormat('MMMM yyyy').format(range.start);
      case _PeriodFilter.custom:
        if (range.start == range.end) return _dayLabel.format(range.start);
        return '${_rangeLabel.format(range.start)} – ${_rangeLabel.format(range.end)}';
    }
  }

  Future<void> _ensureApi() async {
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
      throw StateError('Sign in again to load expenses.');
    }
    api.setAuth(userId: userId, role: role.name);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _ensureApi();
      final api = ref.read(apiClientProvider);
      final range = _activeRange;
      final from = _ymd.format(range.start);
      final to = _ymd.format(range.end);
      final results = await Future.wait([
        api.fetchPnl(from: from, to: to),
        api.fetchExpenseCategories(),
      ]);
      if (!mounted) return;
      setState(() {
        _pnl = results[0] as PnlSummary;
        _categories = results[1] as List<ExpenseCategory>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DioException
            ? messageFromDio(e)
            : e is StateError
                ? e.message
                : 'Could not load expenses: $e';
        _loading = false;
      });
    }
  }

  void _setFilter(_PeriodFilter filter) {
    setState(() {
      _filter = filter;
      if (filter == _PeriodFilter.today ||
          filter == _PeriodFilter.week ||
          filter == _PeriodFilter.month) {
        _day = _today;
      }
    });
    if (filter == _PeriodFilter.custom) {
      _pickCustomRange();
      return;
    }
    _load();
  }

  Future<void> _pickCustomRange() async {
    final initial =
        _customRange ?? DateTimeRange(start: _today.subtract(const Duration(days: 6)), end: _today);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: _today,
      initialDateRange: initial,
      helpText: 'Select expense range',
    );
    if (picked == null) {
      if (_customRange == null && _filter == _PeriodFilter.custom) {
        setState(() => _filter = _PeriodFilter.today);
        await _load();
      }
      return;
    }
    setState(() {
      _filter = _PeriodFilter.custom;
      _customRange = DateTimeRange(
        start: DateTime(picked.start.year, picked.start.month, picked.start.day),
        end: DateTime(picked.end.year, picked.end.month, picked.end.day),
      );
    });
    await _load();
  }

  Future<void> _manageCategories() async {
    await showDialog<void>(
      context: context,
      builder: (context) => _ExpenseCategoriesDialog(
        onChanged: () async {
          await _ensureApi();
          final cats = await ref.read(apiClientProvider).fetchExpenseCategories();
          if (mounted) setState(() => _categories = cats);
        },
      ),
    );
    await _load();
  }

  Future<void> _editExpense(Expense? existing) async {
    if (_categories.isEmpty) {
      final open = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Add a category first'),
          content: const Text('Please add an expense category before recording an expense.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Manage categories')),
          ],
        ),
      );
      if (open == true && mounted) await _manageCategories();
      return;
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => _ExpenseFormDialog(
        existing: existing,
        categories: _categories,
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _deleteExpense(Expense expense) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete expense?'),
        content: Text('Remove “${expense.title}”? This cannot be undone from the list.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _ensureApi();
      await ref.read(apiClientProvider).deleteExpense(expense.id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    final pnl = _pnl;
    final maxCat = pnl == null || pnl.byCategory.isEmpty
        ? 0
        : pnl.byCategory.map((c) => c.amountCents).reduce((a, b) => a > b ? a : b);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Expenses',
          subtitle: 'Sales vs spend for the period. Admin only — loaded from the host.',
          actions: [
            SegmentedTabs<_PeriodFilter>(
              values: const [
                _PeriodFilter.today,
                _PeriodFilter.week,
                _PeriodFilter.month,
                _PeriodFilter.custom,
              ],
              labels: const ['Today', 'This week', 'This month', 'Custom range'],
              selected: _filter,
              onChanged: _setFilter,
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: _manageCategories,
              child: const Text('Manage categories'),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: () => _editExpense(null),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add expense'),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 720;
              final sales = pnl?.salesCents ?? 0;
              final spend = pnl?.expensesCents ?? 0;
              final net = pnl?.netCents ?? 0;
              final cards = [
                _KpiCard(
                  label: 'Sales',
                  value: Money.format(sales, currency),
                  footnote: _periodFootnote,
                  dark: true,
                ),
                _KpiCard(
                  label: 'Expenses',
                  value: Money.format(spend, currency),
                  footnote: '${pnl?.expenses.length ?? 0} entries',
                ),
                _KpiCard(
                  label: 'Net',
                  value: Money.format(net, currency),
                  footnote: net >= 0 ? 'Sales − expenses' : 'Expenses exceed sales',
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
        if (pnl != null && pnl.byCategory.isNotEmpty) ...[
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Spend by category',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSubtle,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final row in pnl.byCategory) ...[
                      _CategoryBar(
                        name: row.name,
                        amountCents: row.amountCents,
                        maxCents: maxCat,
                        currency: currency,
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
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
                        : (pnl?.expenses.isEmpty ?? true)
                            ? const Center(
                                child: Text(
                                  'No expenses in this period',
                                  style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                                ),
                              )
                            : ListView.separated(
                                itemCount: pnl!.expenses.length,
                                separatorBuilder: (_, __) =>
                                    const Divider(height: 1, color: AppColors.border),
                                itemBuilder: (context, i) {
                                  final e = pnl.expenses[i];
                                  final when = DateTime.tryParse(e.spentAt)?.toLocal();
                                  return ListTile(
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                                    minVerticalPadding: 12,
                                    title: Text(
                                      e.title,
                                      style: const TextStyle(
                                        fontFamily: 'Inter',
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Text(
                                      [
                                        e.categoryName,
                                        if (when != null) _whenLabel.format(when),
                                        if (e.description?.trim().isNotEmpty == true) e.description!.trim(),
                                      ].join(' · '),
                                      style: const TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 12,
                                        color: AppColors.textSubtle,
                                      ),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        MoneyText(e.amountCents, currency: currency, fontSize: 15),
                                        const SizedBox(width: 8),
                                        IconButton(
                                          tooltip: 'Edit',
                                          onPressed: () => _editExpense(e),
                                          icon: const Icon(Icons.edit_outlined),
                                        ),
                                        IconButton(
                                          tooltip: 'Delete',
                                          onPressed: () => _deleteExpense(e),
                                          icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                                        ),
                                      ],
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

class _CategoryBar extends StatelessWidget {
  const _CategoryBar({
    required this.name,
    required this.amountCents,
    required this.maxCents,
    required this.currency,
  });

  final String name;
  final int amountCents;
  final int maxCents;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final frac = maxCents <= 0 ? 0.0 : (amountCents / maxCents).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                name,
                style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.text),
              ),
            ),
            MoneyText(amountCents, currency: currency, fontSize: 13, fontWeight: FontWeight.w600),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: frac,
            minHeight: 6,
            backgroundColor: AppColors.border,
            color: AppColors.primary,
          ),
        ),
      ],
    );
  }
}

class _ExpenseFormDialog extends ConsumerStatefulWidget {
  const _ExpenseFormDialog({
    required this.existing,
    required this.categories,
  });

  final Expense? existing;
  final List<ExpenseCategory> categories;

  @override
  ConsumerState<_ExpenseFormDialog> createState() => _ExpenseFormDialogState();
}

class _ExpenseFormDialogState extends ConsumerState<_ExpenseFormDialog> {
  late final TextEditingController _title;
  late final TextEditingController _amount;
  late final TextEditingController _description;
  late String _categoryId;
  late DateTime _spentAt;
  String? _imageUrl;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _title = TextEditingController(text: e?.title ?? '');
    _amount = TextEditingController(
      text: e == null ? '' : (e.amountCents / 100).toStringAsFixed(2),
    );
    _description = TextEditingController(text: e?.description ?? '');
    _categoryId = e?.categoryId ?? widget.categories.first.id;
    if (!widget.categories.any((c) => c.id == _categoryId)) {
      _categoryId = widget.categories.first.id;
    }
    _spentAt = DateTime.tryParse(e?.spentAt ?? '')?.toLocal() ?? DateTime.now();
    _imageUrl = e?.imageUrl;
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<String?> _pickImage() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.first;
    final bytes = file.bytes;
    if (bytes == null) return null;
    if (bytes.length > 800 * 1024) return '__error__';
    final mime = switch (file.extension?.toLowerCase()) {
      'png' => 'image/png',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    return 'data:$mime;base64,${base64Encode(bytes)}';
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _spentAt,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null) return;
    setState(() {
      _spentAt = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _spentAt.hour,
        _spentAt.minute,
      );
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_spentAt),
    );
    if (picked == null) return;
    setState(() {
      _spentAt = DateTime(
        _spentAt.year,
        _spentAt.month,
        _spentAt.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Title is required')));
      return;
    }
    final amountCents = ((double.tryParse(_amount.text.trim()) ?? -1) * 100).round();
    if (amountCents < 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid amount')));
      return;
    }
    setState(() => _busy = true);
    try {
      final session = ref.read(sessionProvider);
      final api = ref.read(apiClientProvider);
      final host = session.hostBaseUrl;
      if (host == null || host.isEmpty) throw StateError('No host');
      api.setBaseUrl(host);
      api.setAuth(userId: session.userId!, role: session.role!.name);
      await api.upsertExpense({
        if (widget.existing != null) 'id': widget.existing!.id,
        'title': title,
        'description': _description.text.trim().isEmpty ? null : _description.text.trim(),
        'category_id': _categoryId,
        'amount_cents': amountCents,
        'image_url': _imageUrl,
        'spent_at': _spentAt.toUtc().toIso8601String(),
      });
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final dateLabel = DateFormat('d MMM yyyy').format(_spentAt);
    final timeLabel = DateFormat('h:mm a').format(_spentAt);

    return AlertDialog(
      title: Text(widget.existing == null ? 'Add expense' : 'Edit expense'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _title,
                maxLength: ValidationLimits.expenseTitle,
                decoration: const InputDecoration(labelText: 'Title', counterText: ''),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _categoryId,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  for (final c in widget.categories)
                    DropdownMenuItem(value: c.id, child: Text(c.name)),
                ],
                onChanged: _busy
                    ? null
                    : (v) {
                        if (v != null) setState(() => _categoryId = v);
                      },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: const InputDecoration(labelText: 'Amount'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _pickDate,
                      icon: const Icon(Icons.calendar_today_outlined, size: 16),
                      label: Text(dateLabel),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _pickTime,
                      icon: const Icon(Icons.schedule_outlined, size: 16),
                      label: Text(timeLabel),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _description,
                maxLength: ValidationLimits.expenseDescription,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () async {
                            final messenger = ScaffoldMessenger.of(context);
                            final picked = await _pickImage();
                            if (!mounted) return;
                            if (picked == null) return;
                            if (picked == '__error__') {
                              messenger.showSnackBar(
                                const SnackBar(content: Text('Image must be under 800 KB')),
                              );
                              return;
                            }
                            setState(() => _imageUrl = picked);
                          },
                    icon: const Icon(Icons.image_outlined, size: 16),
                    label: Text(_imageUrl == null ? 'Add image' : 'Change image'),
                  ),
                  if (_imageUrl != null) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: _busy ? null : () => setState(() => _imageUrl = null),
                      child: const Text('Clear'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Save')),
      ],
    );
  }
}

class _ExpenseCategoriesDialog extends ConsumerStatefulWidget {
  const _ExpenseCategoriesDialog({required this.onChanged});

  final Future<void> Function() onChanged;

  @override
  ConsumerState<_ExpenseCategoriesDialog> createState() => _ExpenseCategoriesDialogState();
}

class _ExpenseCategoriesDialogState extends ConsumerState<_ExpenseCategoriesDialog> {
  final _name = TextEditingController();
  List<ExpenseCategory> _items = const [];
  bool _busy = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final session = ref.read(sessionProvider);
      final api = ref.read(apiClientProvider);
      api.setBaseUrl(session.hostBaseUrl!);
      api.setAuth(userId: session.userId!, role: session.role!.name);
      final list = await api.fetchExpenseCategories();
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _add() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiClientProvider).createExpenseCategory(name);
      _name.clear();
      await _reload();
      await widget.onChanged();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename(ExpenseCategory category) async {
    final controller = TextEditingController(text: category.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename category'),
        content: TextField(
          controller: controller,
          maxLength: ValidationLimits.categoryName,
          decoration: const InputDecoration(labelText: 'Name', counterText: ''),
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    final name = controller.text.trim();
    if (name.isEmpty || name == category.name) return;
    try {
      await ref.read(apiClientProvider).renameExpenseCategory(category.id, name);
      await _reload();
      await widget.onChanged();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _delete(ExpenseCategory category) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete category?'),
        content: Text('Remove “${category.name}”? Categories still used by expenses cannot be deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(apiClientProvider).deleteExpenseCategory(category.id);
      await _reload();
      await widget.onChanged();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Manage expense categories'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _name,
                    maxLength: ValidationLimits.categoryName,
                    decoration: const InputDecoration(
                      labelText: 'New category',
                      hintText: 'e.g. Marketing',
                      counterText: '',
                    ),
                    onSubmitted: (_) => _add(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _busy ? null : _add, child: const Text('Add')),
              ],
            ),
            const SizedBox(height: 16),
            Flexible(
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : _items.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Text('No categories yet', style: TextStyle(color: AppColors.textSubtle)),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount: _items.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (context, i) {
                            final item = _items[i];
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(item.name),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    onPressed: () => _rename(item),
                                    icon: const Icon(Icons.edit_outlined),
                                  ),
                                  IconButton(
                                    onPressed: () => _delete(item),
                                    icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
      ],
    );
  }
}
