import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/models.dart';
import '../../domain/validation_limits.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';
import '../shared_widgets/product_photo.dart';

class ProductsScreen extends ConsumerStatefulWidget {
  const ProductsScreen({super.key, this.query = ''});

  final String query;

  @override
  ConsumerState<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends ConsumerState<ProductsScreen> {
  String? _category;

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(productsProvider).maybeWhen(data: (v) => v, orElse: () => <Product>[]);
    final managed = ref.watch(categoriesProvider).maybeWhen(data: (v) => v, orElse: () => <MenuCategory>[]);
    final currency = ref.watch(currencyProvider);
    final categories = {
      ...managed.map((c) => c.name),
      for (final p in products)
        if (p.category != null && p.category!.isNotEmpty) p.category!,
    };
    final q = widget.query.toLowerCase();
    final rows = products.where((p) {
      final catOk = _category == null || (p.category ?? 'Other') == _category;
      final textOk = q.isEmpty || p.name.toLowerCase().contains(q) || (p.category ?? '').toLowerCase().contains(q);
      return catOk && textOk;
    }).toList();

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Products', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w700, letterSpacing: -0.72)),
                    SizedBox(height: 8),
                    Text('Manage your inventory, pricing, and availability.', style: TextStyle(color: TillColors.muted, fontSize: 16)),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: _manageCategories,
                icon: const Icon(Icons.category_outlined, size: 16),
                label: const Text('Manage categories'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _addProduct,
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add product'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            children: [
              FilterChip(
                label: const Text('All Categories'),
                selected: _category == null,
                onSelected: (_) => setState(() => _category = null),
              ),
              for (final c in categories)
                FilterChip(
                  label: Text(c),
                  selected: _category == c,
                  onSelected: (_) => setState(() => _category = c),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: SingleChildScrollView(
                child: DataTable(
                  headingRowColor: WidgetStateProperty.all(TillColors.headerFill),
                  columns: const [
                    DataColumn(label: Text('NAME')),
                    DataColumn(label: Text('CATEGORY')),
                    DataColumn(label: Text('PRICE'), numeric: true),
                    DataColumn(label: Text('STOCK'), numeric: true),
                    DataColumn(label: Text('STATUS')),
                    DataColumn(label: Text('ACTIONS')),
                  ],
                  rows: [
                    for (final p in rows)
                      DataRow(
                        cells: [
                          DataCell(
                            Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: SizedBox(width: 40, height: 40, child: ProductPhoto(product: p)),
                                ),
                                const SizedBox(width: 12),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                    if (p.variants.isNotEmpty)
                                      Text(
                                        '${p.variants.length} variant${p.variants.length == 1 ? '' : 's'}',
                                        style: const TextStyle(color: TillColors.muted, fontSize: 12),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          DataCell(
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(color: const Color(0xFFE6E8EA), borderRadius: BorderRadius.circular(4)),
                              child: Text(p.category ?? '—', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            ),
                          ),
                          DataCell(
                            Text(
                              p.variants.isEmpty
                                  ? Money.format(p.priceCents, currency)
                                  : 'from ${Money.format(p.displayPriceCents, currency)}',
                            ),
                          ),
                          DataCell(
                            p.trackQty
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (p.stockQty > 0 && p.stockQty < 15)
                                        const Padding(
                                          padding: EdgeInsets.only(right: 6),
                                          child: Icon(Icons.warning_amber_rounded, size: 16, color: TillColors.danger),
                                        ),
                                      Text(
                                        '${p.stockQty}',
                                        style: TextStyle(color: p.stockQty == 0 ? TillColors.muted : TillColors.text),
                                      ),
                                    ],
                                  )
                                : const Text('—', style: TextStyle(color: TillColors.muted)),
                          ),
                          DataCell(
                            Switch(
                              value: p.available,
                              activeTrackColor: TillColors.primary,
                              onChanged: (v) => _toggle(p, v),
                            ),
                          ),
                          DataCell(
                            PopupMenuButton<String>(
                              icon: const Icon(Icons.more_vert),
                              onSelected: (value) {
                                if (value == 'edit') {
                                  _edit(p);
                                } else if (value == 'delete') {
                                  _delete(p);
                                }
                              },
                              itemBuilder: (context) => const [
                                PopupMenuItem(value: 'edit', child: Text('Edit')),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Delete', style: TextStyle(color: TillColors.danger)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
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
            style: FilledButton.styleFrom(backgroundColor: TillColors.danger),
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
    final names = [
      ...{for (final c in managed) c.name},
      if (existing?.category != null && existing!.category!.isNotEmpty) existing.category!,
    ];
    final name = TextEditingController(text: existing?.name ?? '');
    final price = TextEditingController(text: existing == null ? '' : (existing.priceCents / 100).toStringAsFixed(2));
    final stock = TextEditingController(text: existing?.stockQty.toString() ?? '0');
    String? selectedCategory = existing?.category ?? (names.isEmpty ? null : names.first);
    if (selectedCategory != null && !names.contains(selectedCategory)) {
      names.add(selectedCategory);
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
                      style: TextStyle(color: TillColors.muted, fontSize: 13),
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
                    subtitle: const Text('Turn on to keep stock and hide items when sold out'),
                    value: trackQty,
                    onChanged: (v) => setLocal(() => trackQty = v),
                  ),
                  if (trackQty)
                    TextField(
                      controller: stock,
                      decoration: const InputDecoration(labelText: 'Quantity'),
                      keyboardType: TextInputType.number,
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
                    const Text('Optional sizes or options, each with its own price.', style: TextStyle(color: TillColors.muted, fontSize: 12)),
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
      stock.dispose();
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
    final stockValue = stock.text;
    final categoryValue = selectedCategory?.trim() ?? '';
    final descriptionValue = description.text.trim();
    for (final v in variants) {
      v.dispose();
    }
    name.dispose();
    price.dispose();
    stock.dispose();
    description.dispose();

    final priceCents = parsedVariants.isEmpty
        ? ((double.tryParse(priceValue) ?? 0) * 100).round()
        : parsedVariants.map((v) => v.priceCents).reduce((a, b) => a < b ? a : b);
    try {
      final product = await ref.read(apiClientProvider).upsertProduct({
        'id': existing?.id ?? const Uuid().v4(),
        'name': nameValue,
        'price_cents': priceCents,
        'stock_qty': trackQty ? (int.tryParse(stockValue) ?? 0) : (existing?.stockQty ?? 0),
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
            style: FilledButton.styleFrom(backgroundColor: TillColors.danger),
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
                      child: Text('No categories yet', style: TextStyle(color: TillColors.muted)),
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
                                icon: const Icon(Icons.delete_outline, color: TillColors.danger),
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
