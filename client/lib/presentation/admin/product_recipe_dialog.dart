import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api/api_client.dart';
import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../ui/theme/app_colors.dart';

/// Edit per-variant (or product-level) ingredient recipes for a menu item.
Future<void> showProductRecipeDialog(BuildContext context, WidgetRef ref, Product product) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ProductRecipeDialog(product: product),
  );
}

class _DraftLine {
  _DraftLine({required this.ingredientId, required this.qty});
  String ingredientId;
  double qty;
}

class _DraftRecipe {
  _DraftRecipe({this.variantId, List<_DraftLine>? lines}) : lines = lines ?? [];
  String? variantId;
  List<_DraftLine> lines;
}

class _ProductRecipeDialog extends ConsumerStatefulWidget {
  const _ProductRecipeDialog({required this.product});
  final Product product;

  @override
  ConsumerState<_ProductRecipeDialog> createState() => _ProductRecipeDialogState();
}

class _ProductRecipeDialogState extends ConsumerState<_ProductRecipeDialog> {
  final _drafts = <_DraftRecipe>[];
  var _loading = true;
  var _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final recipes = await ref.read(apiClientProvider).fetchProductRecipes(widget.product.id);
      _drafts
        ..clear()
        ..addAll(
          recipes.map(
            (r) => _DraftRecipe(
              variantId: r.variantId,
              lines: r.lines
                  .map((l) => _DraftLine(ingredientId: l.ingredientId, qty: l.qty))
                  .toList(),
            ),
          ),
        );
      if (_drafts.isEmpty) {
        if (widget.product.variants.isEmpty) {
          _drafts.add(_DraftRecipe());
        } else {
          for (final v in widget.product.variants) {
            _drafts.add(_DraftRecipe(variantId: v.id));
          }
        }
      }
    } catch (e) {
      _error = e is ApiException ? e.message : '$e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _variantLabel(String? variantId) {
    if (variantId == null || variantId.isEmpty) return 'Default (no size)';
    for (final v in widget.product.variants) {
      if (v.id == variantId) return v.name;
    }
    return variantId;
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final body = <Map<String, dynamic>>[];
      for (final d in _drafts) {
        final lines = d.lines
            .where((l) => l.ingredientId.isNotEmpty && l.qty > 0)
            .map((l) => {'ingredient_id': l.ingredientId, 'qty': l.qty})
            .toList();
        if (lines.isEmpty) continue;
        body.add({
          'variant_id': d.variantId,
          'lines': lines,
        });
      }
      final saved = await ref.read(apiClientProvider).saveProductRecipes(widget.product.id, body);
      await ref.read(localDbProvider).replaceRecipesForProduct(widget.product.id, saved);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      setState(() => _error = e is ApiException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ingredients = ref.watch(ingredientsProvider).maybeWhen(
          data: (v) => v.where((i) => i.active).toList(),
          orElse: () => <Ingredient>[],
        );

    return AlertDialog(
      title: Text('Recipe · ${widget.product.name}'),
      content: SizedBox(
        width: 560,
        height: 480,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Amounts are per 1 sold unit. Use grams (g), millilitres (ml), or pieces. '
                    'Example: Half chicken = 500 g chicken + 250 g ghee.',
                    style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.textSubtle),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(_error!, style: const TextStyle(color: AppColors.danger, fontFamily: 'Inter')),
                  ],
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView.builder(
                      itemCount: _drafts.length,
                      itemBuilder: (context, i) {
                        final draft = _drafts[i];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  _variantLabel(draft.variantId),
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                for (var li = 0; li < draft.lines.length; li++)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 3,
                                          child: DropdownButtonFormField<String>(
                                            value: draft.lines[li].ingredientId.isEmpty
                                                ? null
                                                : draft.lines[li].ingredientId,
                                            isExpanded: true,
                                            decoration: const InputDecoration(
                                              labelText: 'Ingredient',
                                              isDense: true,
                                            ),
                                            items: [
                                              for (final ing in ingredients)
                                                DropdownMenuItem(
                                                  value: ing.id,
                                                  child: Text('${ing.name} (${ing.unit.label})'),
                                                ),
                                            ],
                                            onChanged: (v) => setState(() {
                                              draft.lines[li].ingredientId = v ?? '';
                                            }),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        SizedBox(
                                          width: 110,
                                          child: TextFormField(
                                            initialValue: draft.lines[li].qty == 0
                                                ? ''
                                                : draft.lines[li].qty.toString(),
                                            decoration: const InputDecoration(
                                              labelText: 'Qty',
                                              isDense: true,
                                            ),
                                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                            inputFormatters: [
                                              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                                            ],
                                            onChanged: (v) {
                                              draft.lines[li].qty = double.tryParse(v) ?? 0;
                                            },
                                          ),
                                        ),
                                        IconButton(
                                          onPressed: () => setState(() => draft.lines.removeAt(li)),
                                          icon: const Icon(Icons.close, size: 18),
                                        ),
                                      ],
                                    ),
                                  ),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    onPressed: ingredients.isEmpty
                                        ? null
                                        : () => setState(() {
                                              draft.lines.add(
                                                _DraftLine(
                                                  ingredientId: ingredients.first.id,
                                                  qty: 0,
                                                ),
                                              );
                                            }),
                                    icon: const Icon(Icons.add, size: 16),
                                    label: const Text('Add ingredient line'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (ingredients.isEmpty)
                    const Text(
                      'Add ingredients under Stock first.',
                      style: TextStyle(fontFamily: 'Inter', color: AppColors.warningText),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _saving || _loading ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save recipes'),
        ),
      ],
    );
  }
}
