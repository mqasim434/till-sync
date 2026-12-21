import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../ui/theme/app_colors.dart';
import '../../ui/widgets/money_text.dart';


bool _isOrderMissingOnHost(Object error) {
  return '$error'.toLowerCase().contains('order not found');
}

/// Result of finishing a bill from the booth dialog.
class FinishBillResult {
  const FinishBillResult({
    required this.order,
    required this.printed,
    this.paid = false,
  });

  final Order order;
  final bool printed;
  final bool paid;
}

Future<FinishBillResult?> showFinishBillDialog(
  BuildContext context, {
  required Order order,
}) {
  return showDialog<FinishBillResult>(
    context: context,
    barrierColor: const Color(0xFF3B3A37).withValues(alpha: 0.72),
    builder: (context) => FinishBillDialog(order: order),
  );
}

class FinishBillDialog extends ConsumerStatefulWidget {
  const FinishBillDialog({super.key, required this.order});

  final Order order;

  @override
  ConsumerState<FinishBillDialog> createState() => _FinishBillDialogState();
}

class _FinishBillDialogState extends ConsumerState<FinishBillDialog> {
  late Order _order;
  late final TextEditingController _charge;
  bool _busy = false;
  bool _printed = false;
  bool _useFixed = false;

  @override
  void initState() {
    super.initState();
    _order = widget.order;
    _charge = TextEditingController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final mode = ref.read(serviceChargeModeProvider);
      final bps = ref.read(serviceChargeBpsProvider);
      setState(() {
        _useFixed = mode == ServiceChargeMode.fixed && bps > 0;
        _charge.text = _suggestedChargeText();
      });
    });
  }

  @override
  void dispose() {
    _charge.dispose();
    super.dispose();
  }

  int get _itemsSubtotal =>
      (_order.totalCents - _order.serviceChargeCents).clamp(0, 1 << 30);

  String _formatMajor(int cents) {
    final v = cents / 100;
    return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
  }

  String _suggestedChargeText() {
    if (_order.serviceChargeCents > 0) {
      return _formatMajor(_order.serviceChargeCents);
    }
    final bps = ref.read(serviceChargeBpsProvider);
    if (_useFixed && bps > 0) {
      final suggested = (_itemsSubtotal * bps / 10000).round();
      return _formatMajor(suggested);
    }
    return '';
  }

  void _applyFixedPrefill() {
    final bps = ref.read(serviceChargeBpsProvider);
    if (!_useFixed || bps <= 0) return;
    final suggested = (_itemsSubtotal * bps / 10000).round();
    _charge.text = _formatMajor(suggested);
  }

  String get _chargeLabel =>
      _order.orderType == OrderType.delivery ? 'Delivery charge' : 'Service charge';

  String _metaLine() {
    final created = DateTime.tryParse(_order.createdAt)?.toLocal();
    final age = created == null
        ? ''
        : '${DateTime.now().difference(created).inMinutes.clamp(0, 999)} min';
    final parts = <String>[
      _order.orderType.label,
      if (_order.tableNumber != null && _order.tableNumber!.isNotEmpty) _order.tableNumber!,
      if (_order.placedByName != null && _order.placedByName!.isNotEmpty)
        'Waiter ${_order.placedByName}',
      if (age.isNotEmpty) age,
    ];
    return parts.join(' · ');
  }

  Future<void> _configureApi() async {
    final session = ref.read(sessionProvider);
    final api = ref.read(apiClientProvider);
    final host = session.hostBaseUrl;
    if (host != null) api.setBaseUrl(host);
    final userId = session.userId;
    final role = session.role;
    if (userId != null && role != null) {
      api.setAuth(userId: userId, role: role.name);
    }
  }

  String _shortPrintError(String? error) {
    if (error == null || error.trim().isEmpty) return '';
    final cut = error.split(RegExp(r'\s+Available:', caseSensitive: false)).first.trim();
    if (cut.length <= 100) return cut;
    return '${cut.substring(0, 97)}…';
  }

  Future<void> _printBill({required bool fromSave}) async {
    if (_busy || _order.isCancelled) return;
    final trimmed = _charge.text.trim();
    final cents = trimmed.isEmpty ? 0 : Money.tryParseToCents(trimmed);
    if (cents == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Enter a valid ${_chargeLabel.toLowerCase()} (0 allowed)')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await _configureApi();
      final result = await ref.read(apiClientProvider).applyOrderServiceCharge(
            orderId: _order.id,
            serviceChargeCents: cents,
          );
      // Charge API success always means the booth bill is done. If an older host
      // omitted printed_at after a printer error, stamp it locally so the card
      // moves to Billed · Unpaid immediately.
      final finalized = result.order.isBillPrinted
          ? result.order
          : result.order.copyWith(
              printedAt: DateTime.now().toUtc().toIso8601String(),
            );
      await ref.read(localDbProvider).upsertOrderFromHost(finalized);
      if (!mounted) return;
      setState(() {
        _order = finalized;
        _printed = true;
      });
      final shortErr = _shortPrintError(result.printError);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.printed
                ? '${finalized.displayId}: bill printed'
                : shortErr.isEmpty
                    ? '${finalized.displayId}: moved to Billed. Printer unavailable — reprint when ready.'
                    : '${finalized.displayId}: moved to Billed. Print later — $shortErr',
          ),
        ),
      );
      Navigator.pop(
        context,
        FinishBillResult(order: finalized, printed: true),
      );
    } catch (e) {
      final missing = _isOrderMissingOnHost(e);
      if (missing) {
        try {
          await ref.read(localDbProvider).deleteOrderLocally(_order.id);
        } catch (_) {}
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            missing
                ? '${_order.displayId} is not on the host.'
                : 'Could not finish bill: $e',
          ),
        ),
      );
      if (missing) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markPaid() async {
    if (_busy || !_printed && _order.printedAt == null) return;
    setState(() => _busy = true);
    try {
      await _configureApi();
      final updated = await ref.read(apiClientProvider).markOrderPaid(_order.id);
      await ref.read(localDbProvider).upsertOrderFromHost(updated);
      if (!mounted) return;
      Navigator.pop(
        context,
        FinishBillResult(order: updated, printed: true, paid: true),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not mark paid: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    final taxBps = ref.watch(taxBpsProvider);
    final bps = ref.watch(serviceChargeBpsProvider);
    final fixedAvailable = bps > 0;
    final chargeCents = Money.parseToCents(_charge.text);
    final taxCents = (_itemsSubtotal * taxBps / 10000).round();
    final total = _itemsSubtotal + chargeCents + taxCents;
    final canMarkPaid = _printed || _order.isBillPrinted;

    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 820),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 16, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Finish bill · ${_order.displayId}',
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _metaLine(),
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 13,
                            color: AppColors.textSubtle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    style: IconButton.styleFrom(
                      side: const BorderSide(color: AppColors.border),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.close, size: 16),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppColors.border),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final item in _order.items)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 28,
                              child: Text(
                                '${item.qty}×',
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                [
                                  item.productName ?? item.productId,
                                  if (item.variantName != null && item.variantName!.isNotEmpty)
                                    item.variantName!,
                                ].join(' · '),
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 14,
                                  color: Color(0xFF3F3F46),
                                ),
                              ),
                            ),
                            Text(
                              _formatMajor(item.lineTotalCents),
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14,
                                color: Color(0xFF3F3F46),
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Divider(color: AppColors.borderStrong, height: 1),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 8),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Items subtotal',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          MoneyText(_itemsSubtotal, currency: currency, fontSize: 14),
                        ],
                      ),
                    ),
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _chargeLabel,
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (fixedAvailable)
                                Container(
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE9E6E0),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    children: [
                                      _ModeChip(
                                        label: 'Manual',
                                        selected: !_useFixed,
                                        onTap: () => setState(() {
                                          _useFixed = false;
                                        }),
                                      ),
                                      _ModeChip(
                                        label: 'Fixed ${(bps / 100).toStringAsFixed(bps % 100 == 0 ? 0 : 1)}%',
                                        selected: _useFixed,
                                        onTap: () => setState(() {
                                          _useFixed = true;
                                          _applyFixedPrefill();
                                        }),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Container(
                            height: 48,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.primary, width: 2),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  Money.symbols[currency] ?? currency,
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 14,
                                    color: AppColors.textSubtle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: _charge,
                                    enabled: !_busy,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                                    ],
                                    style: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: [FontFeature.tabularFigures()],
                                    ),
                                    decoration: InputDecoration(
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      filled: false,
                                      isDense: true,
                                      contentPadding: EdgeInsets.zero,
                                      hintText: '0',
                                      suffixText: _useFixed ? 'prefilled from settings' : null,
                                      suffixStyle: const TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 12,
                                        color: AppColors.textSubtle,
                                        fontWeight: FontWeight.w400,
                                      ),
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final preset in [0, 50, 100, 150])
                                OutlinedButton(
                                  onPressed: _busy
                                      ? null
                                      : () => setState(() {
                                            _useFixed = false;
                                            _charge.text = preset == 0 ? '' : '$preset';
                                          }),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 32),
                                    padding: const EdgeInsets.symmetric(horizontal: 12),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                  child: Text(preset == 0 ? 'No charge' : 'Rs $preset'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Tax (${(taxBps / 100).toStringAsFixed(taxBps % 100 == 0 ? 0 : 1)}%)',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 14,
                              color: Color(0xFF3F3F46),
                            ),
                          ),
                        ),
                        MoneyText(taxCents, currency: currency, fontSize: 14, fontWeight: FontWeight.w400),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        const Expanded(
                          child: Text(
                            'Total to collect',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        MoneyText(total, currency: currency, fontSize: 28, fontWeight: FontWeight.w700),
                      ],
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _busy ? null : () => _printBill(fromSave: true),
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                          child: const Text('Save charge'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          onPressed: _busy ? null : () => _printBill(fromSave: false),
                          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                          icon: _busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.print_outlined, size: 18),
                          label: const Text('Print bill'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: (!_busy && canMarkPaid) ? _markPaid : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      backgroundColor: AppColors.success,
                      disabledBackgroundColor: AppColors.background,
                      disabledForegroundColor: const Color(0xFF71717A),
                    ),
                    child: Text(
                      canMarkPaid ? 'Mark paid' : 'Mark paid (after bill is saved)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'If the printer is offline, the bill still saves. Reprint from the order card when ready.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      color: AppColors.textSubtle,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.surface : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      elevation: selected ? 1 : 0,
      shadowColor: Colors.black26,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? AppColors.text : AppColors.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}
