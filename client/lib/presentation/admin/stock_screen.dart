import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../data/api/api_client.dart';
import '../../domain/models/models.dart';
import '../../domain/validation_limits.dart';
import '../../providers.dart';
import '../../ui/theme/app_colors.dart';
import '../../ui/widgets/page_header.dart';
import '../../ui/widgets/status_badge.dart';

class StockScreen extends ConsumerStatefulWidget {
  const StockScreen({super.key, this.query = ''});

  final String query;

  @override
  ConsumerState<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends ConsumerState<StockScreen> {
  bool _saving = false;

  List<Ingredient> _filtered(List<Ingredient> all) {
    final q = widget.query.trim().toLowerCase();
    final rows = all.where((i) => i.active).toList();
    if (q.isEmpty) return rows;
    return rows.where((i) => i.name.toLowerCase().contains(q)).toList();
  }

  Future<void> _editIngredient([Ingredient? existing]) async {
    final name = TextEditingController(text: existing?.name ?? '');
    final stock = TextEditingController(
      text: existing == null ? '0' : _qtyFieldValue(existing.stockQty, existing.unit),
    );
    final low = TextEditingController(
      text: existing == null ? '0' : _qtyFieldValue(existing.lowStockQty, existing.unit),
    );
    var unit = existing?.unit ?? IngredientUnit.g;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            return AlertDialog(
              title: Text(existing == null ? 'Add ingredient' : 'Edit ingredient'),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: name,
                      maxLength: ValidationLimits.ingredientName,
                      decoration: const InputDecoration(
                        labelText: 'Name',
                        counterText: '',
                      ),
                      textCapitalization: TextCapitalization.words,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<IngredientUnit>(
                      value: unit,
                      decoration: const InputDecoration(labelText: 'Unit'),
                      items: const [
                        DropdownMenuItem(value: IngredientUnit.g, child: Text('Grams (g / kg)')),
                        DropdownMenuItem(value: IngredientUnit.ml, child: Text('Millilitres (ml / L)')),
                        DropdownMenuItem(value: IngredientUnit.pcs, child: Text('Pieces')),
                      ],
                      onChanged: (v) => setLocal(() => unit = v ?? unit),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: stock,
                      decoration: InputDecoration(
                        labelText: unit == IngredientUnit.g
                            ? 'Stock (kg)'
                            : unit == IngredientUnit.ml
                                ? 'Stock (L)'
                                : 'Stock (pcs)',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: low,
                      decoration: InputDecoration(
                        labelText: unit == IngredientUnit.g
                            ? 'Low-stock alert (kg)'
                            : unit == IngredientUnit.ml
                                ? 'Low-stock alert (L)'
                                : 'Low-stock alert (pcs)',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
              ],
            );
          },
        );
      },
    );
    if (ok != true || !mounted) return;
    final trimmed = name.text.trim();
    if (trimmed.isEmpty) return;
    setState(() => _saving = true);
    try {
      final body = <String, dynamic>{
        if (existing != null) 'id': existing.id,
        if (existing == null) 'id': const Uuid().v4(),
        'name': trimmed,
        'unit': unit.apiName,
        'stock_qty': _parseDisplayToBase(stock.text, unit),
        'low_stock_qty': _parseDisplayToBase(low.text, unit),
        'active': true,
      };
      final saved = await ref.read(apiClientProvider).upsertIngredient(body);
      await ref.read(localDbProvider).upsertIngredient(saved);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(existing == null ? 'Ingredient added' : 'Ingredient saved')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.message : '$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _receive(Ingredient ingredient) async {
    final qty = TextEditingController();
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Receive · ${ingredient.name}'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Enter amount to add (${ingredient.unit == IngredientUnit.g ? 'kg' : ingredient.unit == IngredientUnit.ml ? 'L' : 'pcs'}).',
                style: const TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: qty,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Quantity received'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: note,
                maxLength: ValidationLimits.inventoryNote,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  counterText: '',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Receive')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final delta = _parseDisplayToBase(qty.text, ingredient.unit);
    if (delta <= 0) return;
    setState(() => _saving = true);
    try {
      final saved = await ref.read(apiClientProvider).receiveIngredient(
            ingredient.id,
            delta: delta,
            note: note.text.trim().isEmpty ? null : note.text.trim(),
          );
      await ref.read(localDbProvider).upsertIngredient(saved);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.message : '$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setQty(Ingredient ingredient) async {
    final qty = TextEditingController(text: _qtyFieldValue(ingredient.stockQty, ingredient.unit));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Adjust · ${ingredient.name}'),
        content: TextField(
          controller: qty,
          autofocus: true,
          decoration: InputDecoration(
            labelText: ingredient.unit == IngredientUnit.g
                ? 'New stock (kg)'
                : ingredient.unit == IngredientUnit.ml
                    ? 'New stock (L)'
                    : 'New stock (pcs)',
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final stockQty = _parseDisplayToBase(qty.text, ingredient.unit);
    setState(() => _saving = true);
    try {
      final saved = await ref.read(apiClientProvider).setIngredientQty(
            ingredient.id,
            stockQty: stockQty,
            note: 'Manual adjust',
          );
      await ref.read(localDbProvider).upsertIngredient(saved);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.message : '$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static String _qtyFieldValue(double base, IngredientUnit unit) {
    final display = unit == IngredientUnit.pcs ? base : base / 1000;
    if (display == display.roundToDouble()) return '${display.round()}';
    return display.toStringAsFixed(unit == IngredientUnit.pcs ? 1 : 3);
  }

  static double _parseDisplayToBase(String raw, IngredientUnit unit) {
    final v = double.tryParse(raw.trim()) ?? 0;
    if (unit == IngredientUnit.pcs) return v;
    return v * 1000; // kg → g, L → ml
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(ingredientsProvider);
    final products = ref.watch(productsProvider).maybeWhen(data: (v) => v, orElse: () => <Product>[]);
    final trackedProducts = products.where((p) => p.trackQty).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return ColoredBox(
      color: AppColors.background,
      child: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (all) {
          final rows = _filtered(all);
          final lowCount = rows.where((i) => i.isLowStock).length;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Stock',
                subtitle: lowCount > 0
                    ? '$lowCount ingredient${lowCount == 1 ? '' : 's'} low'
                    : 'Ingredients and finished goods',
                actions: [
                  FilledButton.icon(
                    onPressed: _saving ? null : () => _editIngredient(),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add ingredient'),
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  ),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                  children: [
                    const Text(
                      'Ingredients (recipe stock)',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (rows.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          'No ingredients yet. Add raw stock like chicken, ghee, or rice.',
                          style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                        ),
                      )
                    else
                      for (final item in rows)
                        _IngredientCard(
                          ingredient: item,
                          onReceive: () => _receive(item),
                          onAdjust: () => _setQty(item),
                          onEdit: () => _editIngredient(item),
                        ),
                    const SizedBox(height: 28),
                    const Text(
                      'Finished goods (unit stock)',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Products with “Track quantity” on (e.g. cold drinks). Edit stock on the Products screen.',
                      style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.textSubtle),
                    ),
                    const SizedBox(height: 8),
                    if (trackedProducts.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          'No tracked products.',
                          style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                        ),
                      )
                    else
                      for (final p in trackedProducts)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  p.name,
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                              if (p.stockQty <= 0)
                                const StatusBadge(kind: StatusBadgeKind.cancelled, label: 'Out')
                              else if (p.stockQty < 15)
                                StatusBadge(kind: StatusBadgeKind.open, label: 'Low · ${p.stockQty}')
                              else
                                Text(
                                  '${p.stockQty} in stock',
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                            ],
                          ),
                        ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _IngredientCard extends StatelessWidget {
  const _IngredientCard({
    required this.ingredient,
    required this.onReceive,
    required this.onAdjust,
    required this.onEdit,
  });

  final Ingredient ingredient;
  final VoidCallback onReceive;
  final VoidCallback onAdjust;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      decoration: BoxDecoration(
        color: ingredient.isLowStock ? AppColors.warningBg : AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: ingredient.isLowStock ? AppColors.warning : AppColors.border,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        ingredient.name,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    if (ingredient.isLowStock) ...[
                      const SizedBox(width: 8),
                      const StatusBadge(kind: StatusBadgeKind.waitingToSync, label: 'Low stock'),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${ingredient.formatQty()} on hand',
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    color: AppColors.textMuted,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          TextButton(onPressed: onReceive, child: const Text('Receive')),
          TextButton(onPressed: onAdjust, child: const Text('Adjust')),
          IconButton(onPressed: onEdit, icon: const Icon(Icons.edit_outlined, size: 20)),
        ],
      ),
    );
  }
}
