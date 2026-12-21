import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/models.dart';
import '../../domain/stock_availability.dart';
import '../../domain/validation_limits.dart';
import '../../providers.dart';
import '../../ui/theme/app_colors.dart';
import '../../ui/widgets/page_header.dart';
import '../shared_widgets/product_photo.dart';
import 'product_recipe_dialog.dart';

enum _AvailabilityFilter { all, available, hidden }

class ProductsScreen extends ConsumerStatefulWidget {
  const ProductsScreen({super.key, this.query = ''});

  final String query;

  @override
  ConsumerState<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends ConsumerState<ProductsScreen> {
  String? _category;
  _AvailabilityFilter _availability = _AvailabilityFilter.all;
  bool _reordering = false;

  static const _lowStockThreshold = 15;

  String _sizesLabel(Product p, String currency) {
    if (p.variants.isEmpty) return Money.format(p.priceCents, currency);
    return p.variants.map((v) {
      final major = v.priceCents / 100.0;
      final amt = major == major.roundToDouble()
          ? major.round().toString()
          : major.toStringAsFixed(2);
      return '${v.name} $amt';
    }).join(' · ');
  }

  Widget _stockCell(Product p, List<Recipe> recipes, List<Ingredient> ingredients) {
    if (!p.trackQty) {
      return const Text(
        'Not tracked',
        style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.textSubtle),
      );
    }
    if (productHasRecipe(productId: p.id, recipes: recipes)) {
      final canMake = estimatedServingsForProduct(
        product: p,
        recipes: recipes,
        ingredients: ingredients,
      );
      final label = canMake == null ? 'Recipe · Stock tab' : '≈ $canMake can make';
      return Text(
        label,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 13,
          color: (canMake ?? 0) <= 0 ? AppColors.textSubtle : AppColors.text,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    }
    if (p.stockQty > 0 && p.stockQty < _lowStockThreshold) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: AppColors.warningBg,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          'Low · ${p.stockQty}',
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.warningText,
          ),
        ),
      );
    }
    return Text(
      p.stockQty <= 0 ? '0 · add in Stock' : '${p.stockQty} in stock',
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: 13,
        color: p.stockQty == 0 ? AppColors.textSubtle : AppColors.text,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final productsAsync = ref.watch(productsProvider);
    final products = productsAsync.maybeWhen(data: (v) => v, orElse: () => <Product>[]);
    final managed = ref.watch(categoriesProvider).maybeWhen(data: (v) => v, orElse: () => <MenuCategory>[]);
    final recipes = ref.watch(recipesProvider).maybeWhen(data: (v) => v, orElse: () => <Recipe>[]);
    final ingredients = ref.watch(ingredientsProvider).maybeWhen(data: (v) => v, orElse: () => <Ingredient>[]);
    final currency = ref.watch(currencyProvider);
    final dbError = productsAsync.hasError ? productsAsync.error.toString() : null;
    final categories = <String>{
      ...managed.map((c) => c.name),
      for (final p in products)
        if (p.category != null && p.category!.isNotEmpty) p.category!,
    }.toList()
      ..sort();

    final q = widget.query.toLowerCase();
    final searched = products.where((p) {
      return q.isEmpty ||
          p.name.toLowerCase().contains(q) ||
          (p.category ?? '').toLowerCase().contains(q);
    }).toList();

    final catCounts = <String, int>{};
    for (final p in searched) {
      final key = p.category?.isNotEmpty == true ? p.category! : 'Others';
      catCounts[key] = (catCounts[key] ?? 0) + 1;
    }

    final rows = searched.where((p) {
      final catKey = p.category?.isNotEmpty == true ? p.category! : 'Others';
      final catOk = _category == null || catKey == _category;
      final availOk = switch (_availability) {
        _AvailabilityFilter.all => true,
        _AvailabilityFilter.available => p.available,
        _AvailabilityFilter.hidden => !p.available,
      };
      return catOk && availOk;
    }).toList();

    final uniqueCats = {
      ...categories,
      ...catCounts.keys,
    }.toList()
      ..sort();

    final canReorder = !_reordering &&
        widget.query.trim().isEmpty &&
        _availability == _AvailabilityFilter.all &&
        rows.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Products',
          subtitle:
              '${products.length} product${products.length == 1 ? '' : 's'} in ${uniqueCats.length} categor${uniqueCats.length == 1 ? 'y' : 'ies'}. Drag the handle to set Menu order. Hidden items disappear from Menu POS and tablets.',
          actions: [
            OutlinedButton(
              onPressed: _manageCategories,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                side: const BorderSide(color: AppColors.borderStrong),
                foregroundColor: AppColors.text,
                backgroundColor: AppColors.surface,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text(
                'Manage categories',
                style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            FilledButton(
              onPressed: _addProduct,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.surface,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text(
                '+ Add product',
                style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        if (dbError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Material(
              color: AppColors.danger.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Local database error (products not loading):\n$dbError',
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.danger),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _CategoryChip(
                label: 'All · ${searched.length}',
                selected: _category == null,
                onTap: () => setState(() => _category = null),
              ),
              for (final c in uniqueCats)
                _CategoryChip(
                  label: '$c · ${catCounts[c] ?? 0}',
                  selected: _category == c,
                  onTap: () => setState(() => _category = c),
                ),
              const SizedBox(width: 8),
              const Text(
                'Show',
                style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.textMuted),
              ),
              Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.borderStrong),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<_AvailabilityFilter>(
                    value: _availability,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      color: AppColors.text,
                    ),
                    items: const [
                      DropdownMenuItem(value: _AvailabilityFilter.all, child: Text('All statuses')),
                      DropdownMenuItem(value: _AvailabilityFilter.available, child: Text('Available')),
                      DropdownMenuItem(value: _AvailabilityFilter.hidden, child: Text('Hidden')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _availability = v);
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: rows.isEmpty
                    ? const Center(
                        child: Text(
                          'No products match',
                          style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                        ),
                      )
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          return SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SizedBox(
                              width: constraints.maxWidth < 820 ? 820 : constraints.maxWidth,
                              child: Column(
                                children: [
                                  _ProductsTableHeader(showDragHandle: canReorder),
                                  Expanded(
                                    child: ReorderableListView.builder(
                                      buildDefaultDragHandles: false,
                                      itemCount: rows.length,
                                      onReorder: canReorder
                                          ? (oldIndex, newIndex) => _reorderRows(
                                                allProducts: products,
                                                visible: rows,
                                                oldIndex: oldIndex,
                                                newIndex: newIndex,
                                              )
                                          : (_, __) {},
                                      itemBuilder: (context, i) {
                                        final p = rows[i];
                                        return _ProductRow(
                                          key: ValueKey(p.id),
                                          product: p,
                                          sizesLabel: _sizesLabel(p, currency),
                                          stock: _stockCell(p, recipes, ingredients),
                                          showDragHandle: canReorder,
                                          dragIndex: i,
                                          onToggle: (v) => _toggle(p, v),
                                          onEdit: () => _edit(p),
                                          onRecipe: () => showProductRecipeDialog(context, ref, p),
                                          onDelete: () => _delete(p),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Text(
            canReorder
                ? 'Tip: drag ≡ to rearrange. Menu and tablets use this same order. Track cold drinks with quantity; for dishes use Recipe + Stock.'
                : 'Tip: clear search and set Show to All statuses to rearrange. Track cold drinks with quantity; for dishes use Recipe + Stock.',
            style: const TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSubtle),
          ),
        ),
      ],
    );
  }

  Future<void> _reorderRows({
    required List<Product> allProducts,
    required List<Product> visible,
    required int oldIndex,
    required int newIndex,
  }) async {
    if (_reordering || oldIndex == newIndex) return;
    var target = newIndex;
    if (target > oldIndex) target -= 1;

    final nextVisible = List<Product>.from(visible);
    final moved = nextVisible.removeAt(oldIndex);
    nextVisible.insert(target, moved);

    final visibleIds = {for (final p in visible) p.id};
    var vi = 0;
    final orderedIds = <String>[
      for (final p in allProducts)
        if (visibleIds.contains(p.id)) nextVisible[vi++].id else p.id,
    ];

    setState(() => _reordering = true);
    try {
      final saved = await ref.read(apiClientProvider).reorderProducts(orderedIds);
      await ref.read(localDbProvider).replaceCatalog(saved);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save product order: $e')),
      );
    } finally {
      if (mounted) setState(() => _reordering = false);
    }
  }

  Future<void> _toggle(Product p, bool available) async {
    try {
      final saved = await ref.read(apiClientProvider).upsertProduct({
        ...p.toJson(),
        'available': available,
      });
      await ref.read(localDbProvider).upsertProduct(saved);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Need a live host to edit products: $e')));
    }
  }

  Future<void> _delete(Product product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete product'),
        content: Text('Remove “${product.name}” from the menu? Past orders will still show this item.'),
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
    if (confirmed != true) return;
    try {
      await ref.read(apiClientProvider).deleteProduct(product.id);
      await ref.read(localDbProvider).deleteProduct(product.id);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not delete product: $e')));
    }
  }

  Future<void> _refreshCategories() async {
    try {
      final items = await ref.read(apiClientProvider).fetchCategories();
      await ref.read(localDbProvider).replaceCategories(items);
    } catch (_) {}
  }

  Future<void> _manageCategories() async {
    await _refreshCategories();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => const _CategoriesDialog(),
    );
  }

  Future<void> _addProduct() async {
    await _refreshCategories();
    if (!mounted) return;
    final managed = ref.read(categoriesProvider).maybeWhen(data: (v) => v, orElse: () => <MenuCategory>[]);
    if (managed.isEmpty) {
      final openManager = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Add a category first'),
          content: const Text('Please add a category first before you can add a product.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Add category')),
          ],
        ),
      );
      if (openManager == true && mounted) await _manageCategories();
      return;
    }
    await _edit(null);
  }

  Future<void> _edit(Product? existing) async {
    await _refreshCategories();
    if (!mounted) return;
    final managed = ref.read(categoriesProvider).maybeWhen(data: (v) => v, orElse: () => <MenuCategory>[]);
    // LinkedHashSet keeps order and avoids duplicate DropdownMenuItem values
    // (product.category often already exists in managed categories).
    final names = <String>{
      for (final c in managed)
        if (c.name.trim().isNotEmpty) c.name.trim(),
      if (existing?.category != null && existing!.category!.trim().isNotEmpty) existing.category!.trim(),
    }.toList();
    final name = TextEditingController(text: existing?.name ?? '');
    final price = TextEditingController(text: existing == null ? '' : (existing.priceCents / 100).toStringAsFixed(2));
    String? selectedCategory = existing?.category?.trim();
    if (selectedCategory != null && selectedCategory.isEmpty) selectedCategory = null;
    if (selectedCategory == null || !names.contains(selectedCategory)) {
      selectedCategory = names.isEmpty ? null : names.first;
    }
    final description = TextEditingController(text: existing?.description ?? '');
    var available = existing?.available ?? true;
    var trackQty = existing?.trackQty ?? true;
    var imageUrl = existing?.imageUrl;
    final variants = [
      for (final v in existing?.variants ?? const <ProductVariant>[])
        _VariantDraft(
          id: v.id,
          name: v.name,
          price: (v.priceCents / 100).toStringAsFixed(2),
        ),
    ];

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(existing == null ? 'Add product' : 'Edit product'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ImagePickerRow(
                    name: name.text,
                    imageUrl: imageUrl,
                    onPick: () async {
                      final picked = await _pickImage();
                      if (picked == null) return;
                      if (picked == '__error__') {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Image must be under 800 KB')),
                        );
                        return;
                      }
                      setLocal(() => imageUrl = picked);
                    },
                    onClear: imageUrl == null ? null : () => setLocal(() => imageUrl = null),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: name,
                    maxLength: ValidationLimits.productName,
                    decoration: const InputDecoration(labelText: 'Name', counterText: ''),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: price,
                    decoration: const InputDecoration(labelText: 'Price'),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  ),
                  const SizedBox(height: 8),
                  if (names.isEmpty)
                    const Text(
                      'Add a category first from Manage categories.',
                      style: TextStyle(color: AppColors.textSubtle, fontSize: 13),
                    )
                  else
                    DropdownButtonFormField<String>(
                      value: selectedCategory,
                      decoration: const InputDecoration(labelText: 'Category'),
                      items: [
                        for (final c in names) DropdownMenuItem(value: c, child: Text(c)),
                      ],
                      onChanged: (v) => setLocal(() => selectedCategory = v),
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: description,
                    maxLength: ValidationLimits.orderNote,
                    decoration: const InputDecoration(labelText: 'Description', counterText: ''),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Available'),
                    value: available,
                    onChanged: (v) => setLocal(() => available = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Track quantity'),
                    subtitle: const Text(
                      'On: Stock tab controls qty (or recipe stock). Off: keep selling even at zero.',
                    ),
                    value: trackQty,
                    onChanged: (v) => setLocal(() => trackQty = v),
                  ),
                  if (trackQty)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 4),
                      child: Text(
                        'Add or adjust stock under Stock. Recipe dishes use linked ingredients; standalone items (e.g. cold drinks) are stocked as products.',
                        style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSubtle),
                      ),
                    ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Text('Variants', style: TextStyle(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () {
                          setLocal(() {
                            variants.add(_VariantDraft(price: price.text.trim().isEmpty ? '0.00' : price.text.trim()));
                          });
                        },
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add variant'),
                      ),
                    ],
                  ),
                  if (variants.isEmpty)
                    const Text('Optional sizes or options, each with its own price.', style: TextStyle(color: AppColors.textSubtle, fontSize: 12)),
                  for (var i = 0; i < variants.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: variants[i].name,
                              maxLength: ValidationLimits.variantName,
                              decoration: const InputDecoration(
                                labelText: 'Variant name',
                                hintText: 'e.g. Large',
                                counterText: '',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: variants[i].price,
                              decoration: const InputDecoration(labelText: 'Price'),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            ),
                          ),
                          IconButton(
                            onPressed: () => setLocal(() {
                              variants[i].dispose();
                              variants.removeAt(i);
                            }),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
          ],
        ),
      ),
    );

    if (saved != true) {
      for (final v in variants) {
        v.dispose();
      }
      name.dispose();
      price.dispose();
      description.dispose();
      return;
    }

    final parsedVariants = [
      for (final v in variants)
        if (v.name.text.trim().isNotEmpty)
          ProductVariant(
            id: v.id,
            name: v.name.text.trim(),
            priceCents: ((double.tryParse(v.price.text) ?? 0) * 100).round(),
          ),
    ];
    final nameValue = name.text.trim();
    final priceValue = price.text;
    final categoryValue = selectedCategory?.trim() ?? '';
    final descriptionValue = description.text.trim();
    for (final v in variants) {
      v.dispose();
    }
    name.dispose();
    price.dispose();
    description.dispose();

    final priceCents = parsedVariants.isEmpty
        ? ((double.tryParse(priceValue) ?? 0) * 100).round()
        : parsedVariants.map((v) => v.priceCents).reduce((a, b) => a < b ? a : b);
    try {
      final product = await ref.read(apiClientProvider).upsertProduct({
        'id': existing?.id ?? const Uuid().v4(),
        'name': nameValue,
        'price_cents': priceCents,
        // Qty is managed only on Stock tab; preserve existing / default 0 for new.
        'stock_qty': existing?.stockQty ?? 0,
        'category': categoryValue.isEmpty ? null : categoryValue,
        'description': descriptionValue,
        'image_url': imageUrl,
        'available': available,
        'track_qty': trackQty,
        'variants': parsedVariants.map((v) => v.toJson()).toList(),
      });
      await ref.read(localDbProvider).upsertProduct(product);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save product: $e')));
    }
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
}

class _CategoriesDialog extends ConsumerStatefulWidget {
  const _CategoriesDialog();

  @override
  ConsumerState<_CategoriesDialog> createState() => _CategoriesDialogState();
}

class _CategoriesDialogState extends ConsumerState<_CategoriesDialog> {
  final _name = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final items = await ref.read(apiClientProvider).fetchCategories();
    await ref.read(localDbProvider).replaceCategories(items);
  }

  Future<void> _add() async {
    final value = _name.text.trim();
    if (value.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiClientProvider).createCategory(value);
      _name.clear();
      await _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename(MenuCategory category) async {
    final editor = TextEditingController(text: category.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename category'),
        content: TextField(
          controller: editor,
          autofocus: true,
          maxLength: ValidationLimits.categoryName,
          decoration: const InputDecoration(labelText: 'Name', counterText: ''),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    );
    final next = editor.text.trim();
    editor.dispose();
    if (ok != true || next.isEmpty || next == category.name) return;
    try {
      await ref.read(apiClientProvider).renameCategory(category.id, next);
      await _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _delete(MenuCategory category) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete category'),
        content: Text('Remove “${category.name}”? Products in this category stay on the menu.'),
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
      await ref.read(apiClientProvider).deleteCategory(category.id);
      await _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(categoriesProvider).maybeWhen(data: (v) => v, orElse: () => <MenuCategory>[]);
    return AlertDialog(
      title: const Text('Manage categories'),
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
                      hintText: 'e.g. Mains',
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
              child: items.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Text('No categories yet', style: TextStyle(color: AppColors.textSubtle)),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final item = items[i];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(item.name),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(onPressed: () => _rename(item), icon: const Icon(Icons.edit_outlined)),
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

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Hug content — Container+alignment expands to Wrap's max width and stacks full-width.
    return Material(
      color: selected ? AppColors.text : AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: selected ? AppColors.text : AppColors.borderStrong),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: selected ? AppColors.surface : const Color(0xFF3F3F46),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductsTableHeader extends StatelessWidget {
  const _ProductsTableHeader({required this.showDragHandle});

  final bool showDragHandle;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontFamily: 'Inter',
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: AppColors.textSubtle,
    );
    return Container(
      color: AppColors.background,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          if (showDragHandle) const SizedBox(width: 36),
          const Expanded(flex: 4, child: Text('Product', style: style)),
          const Expanded(flex: 2, child: Text('Category', style: style)),
          const Expanded(flex: 4, child: Text('Sizes and prices', style: style)),
          const Expanded(flex: 2, child: Text('Stock', style: style)),
          const Expanded(flex: 2, child: Text('Available', style: style)),
          const SizedBox(
            width: 56,
            child: Align(
              alignment: Alignment.centerRight,
              child: Text('Actions', style: style),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({
    super.key,
    required this.product,
    required this.sizesLabel,
    required this.stock,
    required this.onToggle,
    required this.onEdit,
    required this.onRecipe,
    required this.onDelete,
    this.showDragHandle = false,
    this.dragIndex = 0,
  });

  final Product product;
  final String sizesLabel;
  final Widget stock;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;
  final VoidCallback onRecipe;
  final VoidCallback onDelete;
  final bool showDragHandle;
  final int dragIndex;

  @override
  Widget build(BuildContext context) {
    final hidden = !product.available;
    final cat = product.category?.isNotEmpty == true ? product.category! : 'Others';

    return Material(
      color: AppColors.surface,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.border)),
        ),
        child: Row(
          children: [
            if (showDragHandle)
              ReorderableDragStartListener(
                index: dragIndex,
                child: const SizedBox(
                  width: 36,
                  height: 44,
                  child: Icon(Icons.drag_handle, size: 20, color: AppColors.textSubtle),
                ),
              ),
            Expanded(
              flex: 4,
              child: Row(
                children: [
                  Opacity(
                    opacity: hidden ? 0.55 : 1,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(width: 48, height: 48, child: ProductPhoto(product: product)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product.name,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: hidden ? AppColors.textMuted : AppColors.text,
                          ),
                        ),
                        if (hidden)
                          const Text(
                            'Hidden from menu',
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
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.neutralBadgeBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    cat,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              flex: 4,
              child: Text(
                sizesLabel,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  color: AppColors.textMuted,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Expanded(flex: 2, child: Align(alignment: Alignment.centerLeft, child: stock)),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Switch(
                  value: product.available,
                  activeTrackColor: AppColors.success,
                  activeColor: AppColors.surface,
                  inactiveTrackColor: AppColors.borderStrong,
                  inactiveThumbColor: AppColors.surface,
                  onChanged: onToggle,
                ),
              ),
            ),
            SizedBox(
              width: 56,
              child: Align(
                alignment: Alignment.centerRight,
                child: PopupMenuButton<String>(
                  tooltip: 'Edit ${product.name}',
                  onSelected: (v) {
                    if (v == 'edit') onEdit();
                    if (v == 'recipe') onRecipe();
                    if (v == 'delete') onDelete();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'recipe', child: Text('Recipe')),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text('Delete', style: TextStyle(color: AppColors.danger)),
                    ),
                  ],
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Icon(Icons.edit_outlined, size: 16, color: AppColors.textMuted),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VariantDraft {
  _VariantDraft({String? id, String name = '', String price = ''})
      : id = id ?? const Uuid().v4(),
        name = TextEditingController(text: name),
        price = TextEditingController(text: price);

  final String id;
  final TextEditingController name;
  final TextEditingController price;

  void dispose() {
    name.dispose();
    price.dispose();
  }
}

class _ImagePickerRow extends StatelessWidget {
  const _ImagePickerRow({
    required this.name,
    required this.imageUrl,
    required this.onPick,
    this.onClear,
  });

  final String name;
  final String? imageUrl;
  final VoidCallback onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final preview = Product(
      id: 'preview',
      name: name.isEmpty ? 'Product' : name,
      priceCents: 0,
      stockQty: 0,
      imageUrl: imageUrl,
      updatedAt: '',
    );
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(width: 72, height: 72, child: ProductPhoto(product: preview)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OutlinedButton.icon(
                onPressed: onPick,
                icon: const Icon(Icons.image_outlined, size: 16),
                label: Text(imageUrl == null ? 'Add image' : 'Change image'),
              ),
              if (onClear != null)
                TextButton(
                  onPressed: onClear,
                  child: const Text('Remove image'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
