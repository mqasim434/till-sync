import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../data/api/api_client.dart';
import '../../domain/ingredient_qty.dart';
import '../../domain/models/models.dart';
import '../../domain/stock_availability.dart';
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

  List<Ingredient> _filteredIngredients(List<Ingredient> all) {
    final q = widget.query.trim().toLowerCase();
    final rows = all.where((i) => i.active).toList();
    if (q.isEmpty) return rows;
    return rows.where((i) => i.name.toLowerCase().contains(q)).toList();
  }

  List<Product> _standaloneTrackedProducts(List<Product> products, List<Recipe> recipes) {
    final q = widget.query.trim().toLowerCase();
    final rows = products
        .where(
          (p) =>
              p.trackQty &&
              !productHasRecipe(productId: p.id, recipes: recipes),
        )
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (q.isEmpty) return rows;
    return rows.where((p) => p.name.toLowerCase().contains(q)).toList();
  }

  Future<void> _addStockChooser() async {
    final choice = await showDialog<_AddStockKind>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add stock'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Choose what you are stocking.',
                style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle, fontSize: 13),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.pop(ctx, _AddStockKind.recipeIngredient),
                icon: const Icon(Icons.soup_kitchen_outlined, size: 18),
                label: const Text('Recipe Ingredient'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(ctx, _AddStockKind.product),
                icon: const Icon(Icons.local_drink_outlined, size: 18),
                label: const Text('Product'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == _AddStockKind.recipeIngredient) {
      await _editIngredient();
    } else {
      await _addOrReceiveProductStock(null, initialMode: _ProductStockMode.set);
    }
  }

  Future<void> _editIngredient([Ingredient? existing]) async {
    final name = TextEditingController(text: existing?.name ?? '');
    final stock = TextEditingController(
      text: existing == null
          ? '0'
          : formatIngredientFieldValue(existing.stockQty, existing.unit),
    );
    final low = TextEditingController(
      text: existing == null
          ? '0'
          : formatIngredientFieldValue(existing.lowStockQty, existing.unit),
    );
    var unit = existing?.unit ?? IngredientUnit.g;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            return AlertDialog(
              title: Text(existing == null ? 'Add recipe ingredient' : 'Edit recipe ingredient'),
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
        'stock_qty': parseIngredientDisplayToBase(stock.text, unit),
        'low_stock_qty': parseIngredientDisplayToBase(low.text, unit),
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
    final delta = parseIngredientDisplayToBase(qty.text, ingredient.unit);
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
    final qty = TextEditingController(
      text: formatIngredientFieldValue(ingredient.stockQty, ingredient.unit),
    );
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
    final stockQty = parseIngredientDisplayToBase(qty.text, ingredient.unit);
    if (stockQty < 0) return;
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

  /// Pick a standalone tracked product and set/receive its unit stock.
  Future<void> _addOrReceiveProductStock(
    Product? existing, {
    _ProductStockMode initialMode = _ProductStockMode.receive,
  }) async {
    final products = ref.read(productsProvider).maybeWhen(data: (v) => v, orElse: () => <Product>[]);
    final recipes = ref.read(recipesProvider).maybeWhen(data: (v) => v, orElse: () => <Recipe>[]);
    final candidates = _standaloneTrackedProducts(products, recipes);
    if (candidates.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No standalone tracked products. Add a product with Track quantity on and no recipe first.',
          ),
        ),
      );
      return;
    }

    Product? selected = existing ?? candidates.first;
    final qty = TextEditingController(
      text: initialMode == _ProductStockMode.set && existing != null
          ? '${existing.stockQty}'
          : '',
    );
    final note = TextEditingController();
    var mode = initialMode;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            return AlertDialog(
              title: Text(existing == null ? 'Product stock' : 'Stock · ${existing.name}'),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (existing == null) ...[
                      DropdownButtonFormField<Product>(
                        value: selected,
                        decoration: const InputDecoration(labelText: 'Product'),
                        items: [
                          for (final p in candidates)
                            DropdownMenuItem(value: p, child: Text('${p.name} (${p.stockQty} on hand)')),
                        ],
                        onChanged: (v) => setLocal(() {
                          selected = v;
                          if (mode == _ProductStockMode.set && v != null) {
                            qty.text = '${v.stockQty}';
                          }
                        }),
                      ),
                      const SizedBox(height: 12),
                    ],
                    SegmentedButton<_ProductStockMode>(
                      segments: const [
                        ButtonSegment(value: _ProductStockMode.receive, label: Text('Receive')),
                        ButtonSegment(value: _ProductStockMode.set, label: Text('Set qty')),
                      ],
                      selected: {mode},
                      onSelectionChanged: (s) => setLocal(() => mode = s.first),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: qty,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: mode == _ProductStockMode.receive ? 'Quantity received' : 'New stock qty',
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
              ],
            );
          },
        );
      },
    );
    if (ok != true || !mounted || selected == null) return;
    final n = int.tryParse(qty.text.trim()) ?? -1;
    if (n < 0 || (mode == _ProductStockMode.receive && n == 0)) return;
    setState(() => _saving = true);
    try {
      final Product saved;
      if (mode == _ProductStockMode.receive) {
        saved = await ref.read(apiClientProvider).receiveProductStock(
              selected!.id,
              delta: n,
              note: note.text.trim().isEmpty ? null : note.text.trim(),
            );
      } else {
        saved = await ref.read(apiClientProvider).setProductStockQty(
              selected!.id,
              stockQty: n,
              note: note.text.trim().isEmpty ? null : note.text.trim(),
            );
      }
      await ref.read(localDbProvider).upsertProduct(saved);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${saved.name}: ${saved.stockQty} in stock')),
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

  Future<void> _receiveProduct(Product product) =>
      _addOrReceiveProductStock(product, initialMode: _ProductStockMode.receive);

  Future<void> _adjustProduct(Product product) =>
      _addOrReceiveProductStock(product, initialMode: _ProductStockMode.set);

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(ingredientsProvider);
    final products = ref.watch(productsProvider).maybeWhen(data: (v) => v, orElse: () => <Product>[]);
    final recipes = ref.watch(recipesProvider).maybeWhen(data: (v) => v, orElse: () => <Recipe>[]);
    final standalone = _standaloneTrackedProducts(products, recipes);

    return ColoredBox(
      color: AppColors.background,
      child: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (all) {
          final rows = _filteredIngredients(all);
          final lowCount = rows.where((i) => i.isLowStock).length;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Stock',
                subtitle: lowCount > 0
                    ? '$lowCount ingredient${lowCount == 1 ? '' : 's'} low'
                    : 'Recipe ingredients and standalone products',
                actions: [
                  FilledButton.icon(
                    onPressed: _saving ? null : _addStockChooser,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add stock'),
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  ),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                  children: [
                    const Text(
                      'Recipe ingredients',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Raw items used in recipes (chicken, ghee, rice…). Link them on a product’s Recipe.',
                      style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.textSubtle),
                    ),
                    const SizedBox(height: 8),
                    if (rows.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          'No recipe ingredients yet. Tap Add stock → Recipe Ingredient.',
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
                      'Standalone products',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Tracked products with no recipe (e.g. cold drinks). Receive or set quantity here.',
                      style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.textSubtle),
                    ),
                    const SizedBox(height: 8),
                    if (standalone.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          'No standalone tracked products. Add a product with Track quantity on and without a recipe.',
                          style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                        ),
                      )
                    else
                      for (final p in standalone)
                        _ProductStockCard(
                          product: p,
                          onReceive: () => _receiveProduct(p),
                          onAdjust: () => _adjustProduct(p),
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

enum _AddStockKind { recipeIngredient, product }

enum _ProductStockMode { receive, set }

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

class _ProductStockCard extends StatelessWidget {
  const _ProductStockCard({
    required this.product,
    required this.onReceive,
    required this.onAdjust,
  });

  final Product product;
  final VoidCallback onReceive;
  final VoidCallback onAdjust;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      decoration: BoxDecoration(
        color: product.stockQty <= 0 ? AppColors.warningBg : AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: product.stockQty <= 0 ? AppColors.warning : AppColors.border,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  product.stockQty <= 0 ? '0 on hand — add stock to sell normally' : '${product.stockQty} on hand',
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
          if (product.stockQty <= 0)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: StatusBadge(kind: StatusBadgeKind.cancelled, label: 'Out'),
            ),
          TextButton(onPressed: onReceive, child: const Text('Receive')),
          TextButton(onPressed: onAdjust, child: const Text('Adjust')),
        ],
      ),
    );
  }
}
