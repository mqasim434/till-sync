import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../domain/floor_selection.dart';
import '../../domain/models/models.dart';
import '../../domain/stock_availability.dart';
import '../../domain/validation_limits.dart';
import '../../providers.dart';
import '../../ui/theme/app_colors.dart';
import '../../ui/widgets/money_text.dart';
import '../../ui/widgets/qty_stepper.dart';
import 'product_photo.dart';

class MenuOrderBuilder extends ConsumerStatefulWidget {
  const MenuOrderBuilder({
    super.key,
    required this.title,
    this.showPageTitle = true,
    this.onSubmitted,
    this.orderSource = OrderSource.tablet,
    this.compact = false,
    this.editingOrder,
  });

  final String title;
  final bool showPageTitle;
  final VoidCallback? onSubmitted;
  final OrderSource orderSource;
  final bool compact;

  /// When set, submit updates this pending order instead of creating a new one.
  final Order? editingOrder;

  @override
  ConsumerState<MenuOrderBuilder> createState() => _MenuOrderBuilderState();
}

class _MenuOrderBuilderState extends ConsumerState<MenuOrderBuilder> {
  final _search = TextEditingController();
  final _table = TextEditingController();
  final _customer = TextEditingController();
  final _categoryScroll = ScrollController();
  String _query = '';
  String _category = 'All Items';
  OrderType _orderType = OrderType.dineIn;
  String? _selectedHallId;
  String? _selectedTableId;
  bool _submitting = false;
  bool _seededEdit = false;
  bool _showPhoneCart = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _seedEditingOrder());
  }

  void _seedEditingOrder() {
    final order = widget.editingOrder;
    if (order == null || _seededEdit) return;
    _seededEdit = true;
    final products = ref
        .read(productsProvider)
        .maybeWhen(data: (v) => v, orElse: () => <Product>[]);
    final lines = <CartLine>[];
    for (final item in order.items) {
      Product? product;
      for (final p in products) {
        if (p.id == item.productId) {
          product = p;
          break;
        }
      }
      product ??= Product(
        id: item.productId,
        name: item.productName ?? 'Item',
        priceCents: item.unitPriceCents,
        stockQty: 999,
        available: true,
        trackQty: false,
        updatedAt: order.createdAt,
      );
      ProductVariant? variant;
      final vn = item.variantName;
      if (vn != null && vn.isNotEmpty) {
        for (final v in product.variants) {
          if (v.name == vn) {
            variant = v;
            break;
          }
        }
        variant ??= ProductVariant(
          id: 'edit-$vn',
          name: vn,
          priceCents: item.unitPriceCents,
        );
      }
      lines.add(CartLine(product: product, qty: item.qty, variant: variant));
    }
    ref.read(cartProvider.notifier).replaceAll(lines);
    _customer.text = order.note ?? '';
    _orderType = order.orderType;
    if (order.tableNumber != null && order.orderType != OrderType.dineIn) {
      _table.text = order.tableNumber!;
    }
    _ensureEditingTable(ref.read(floorPlanProvider));
    setState(() {});
  }

  void _ensureEditingTable(FloorPlan floor) {
    final order = widget.editingOrder;
    if (order == null || order.orderType != OrderType.dineIn) return;
    if (_selectedTableId != null) {
      final stillThere = floor.tables.any((t) => t.id == _selectedTableId);
      if (stillThere) return;
    }
    DiningTable? match;
    for (final t in floor.tables) {
      if (order.tableId != null && t.id == order.tableId) {
        match = t;
        break;
      }
    }
    match ??= () {
      for (final t in floor.tables) {
        if (t.name == order.tableNumber) return t;
      }
      return null;
    }();
    if (match != null) {
      _selectedTableId = match.id;
      _selectedHallId = match.hallId;
    } else if (order.tableNumber != null && order.tableNumber!.isNotEmpty) {
      _table.text = order.tableNumber!;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _table.dispose();
    _customer.dispose();
    _categoryScroll.dispose();
    super.dispose();
  }

  /// Horizontal category pills with a thin elegant scrollbar for mouse users,
  /// plus mouse-wheel scrolling mapped to the horizontal axis.
  Widget _scrollableCategoryBar({
    required double height,
    required double horizontalPadding,
    required Widget list,
    double thickness = 6,
  }) {
    return SizedBox(
      height: height,
      child: Listener(
        onPointerSignal: (signal) {
          if (signal is! PointerScrollEvent) return;
          if (!_categoryScroll.hasClients) return;
          final next = (_categoryScroll.offset + signal.scrollDelta.dy).clamp(
            _categoryScroll.position.minScrollExtent,
            _categoryScroll.position.maxScrollExtent,
          );
          if (next != _categoryScroll.offset) {
            _categoryScroll.jumpTo(next);
          }
        },
        child: RawScrollbar(
          controller: _categoryScroll,
          thumbVisibility: true,
          trackVisibility: false,
          thickness: thickness,
          radius: const Radius.circular(999),
          thumbColor: AppColors.textSubtle.withValues(alpha: 0.4),
          minThumbLength: 36,
          padding: EdgeInsets.fromLTRB(horizontalPadding, 0, horizontalPadding, 2),
          scrollbarOrientation: ScrollbarOrientation.bottom,
          child: list,
        ),
      ),
    );
  }

  String? _mergeOrderNote(String? customerNote, String? stockOverrideNote) {
    final parts = <String>[
      if (customerNote != null && customerNote.trim().isNotEmpty) customerNote.trim(),
      if (stockOverrideNote != null && stockOverrideNote.trim().isNotEmpty)
        'Stock override: ${stockOverrideNote.trim()}',
    ];
    if (parts.isEmpty) return null;
    final joined = parts.join(' · ');
    if (joined.length <= ValidationLimits.orderNote) return joined;
    return joined.substring(0, ValidationLimits.orderNote);
  }

  /// Returns override note when confirmed, or null if cancelled.
  Future<String?> _promptStockOverride(List<String> shortfalls) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Stock not available'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'System stock is low or zero for:\n• ${shortfalls.join('\n• ')}\n\n'
                  'Kitchen may still have stock. You can order anyway, but a note is required.',
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 14, height: 1.35),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: note,
                  autofocus: true,
                  maxLength: ValidationLimits.orderNote,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Why are you ordering anyway? (required)',
                    hintText: 'e.g. Chef confirmed leftover chicken in kitchen',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (note.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Order anyway'),
            ),
          ],
        );
      },
    );
    final text = note.text.trim();
    note.dispose();
    if (ok != true || text.isEmpty) return null;
    return text;
  }

  Future<void> _submit() async {
    final cart = ref.read(cartProvider);
    final session = ref.read(sessionProvider);
    if (cart.isEmpty || session.userId == null || _submitting) return;

    String? tableNumber = _table.text.trim().isEmpty
        ? null
        : _table.text.trim().substring(
            0,
            _table.text.trim().length.clamp(0, ValidationLimits.tableNumber),
          );
    final customerNote = _customer.text.trim().isEmpty
        ? null
        : _customer.text.trim().substring(
            0,
            _customer.text.trim().length.clamp(0, ValidationLimits.orderNote),
          );
    String? tableId;
    if (_orderType == OrderType.dineIn) {
      if (_selectedTableId == null && widget.editingOrder != null) {
        tableId = widget.editingOrder!.tableId;
        tableNumber = widget.editingOrder!.tableNumber;
      }
      if (_selectedTableId == null &&
          (tableNumber == null || tableNumber.isEmpty)) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Select a table for dine-in orders')),
        );
        return;
      }
      if (_selectedTableId != null) {
        tableId = _selectedTableId;
        DiningTable? table;
        for (final t in ref.read(floorPlanProvider).tables) {
          if (t.id == tableId) {
            table = t;
            break;
          }
        }
        tableNumber = table?.name ?? tableNumber;
      }
    } else if (_orderType == OrderType.delivery &&
        (tableNumber == null || tableNumber.isEmpty)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.orderSource == OrderSource.online
                ? 'Enter customer phone'
                : 'Enter delivery details',
          ),
        ),
      );
      return;
    }

    final recipes = ref.read(recipesProvider).maybeWhen(data: (v) => v, orElse: () => <Recipe>[]);
    final ingredients =
        ref.read(ingredientsProvider).maybeWhen(data: (v) => v, orElse: () => <Ingredient>[]);
    final shortfalls = cartStockShortfalls(
      lines: [
        for (final l in cart) (product: l.product, variant: l.variant, qty: l.qty),
      ],
      recipes: recipes,
      ingredients: ingredients,
    );
    String? stockOverrideNote;
    if (shortfalls.isNotEmpty) {
      stockOverrideNote = await _promptStockOverride(shortfalls);
      if (stockOverrideNote == null || stockOverrideNote.trim().isEmpty) return;
    }
    final mergedNote = _mergeOrderNote(customerNote, stockOverrideNote);

    setState(() => _submitting = true);
    try {
      final editing = widget.editingOrder;
      if (editing != null) {
        final api = ref.read(apiClientProvider);
        final host = session.hostBaseUrl;
        if (host != null) api.setBaseUrl(host);
        api.setAuth(userId: session.userId!, role: session.role!.name);
        final subtotal = cart.fold(0, (sum, l) => sum + l.lineTotalCents);
        final tax = (subtotal * ref.read(taxBpsProvider) / 10000).round();
        final stamped = <Map<String, dynamic>>[];
        const uuid = Uuid();
        for (final l in cart) {
          stamped.add({
            'id': uuid.v4(),
            'product_id': l.product.id,
            'qty': l.qty,
            'unit_price_cents': l.unitPriceCents,
            if (l.variant?.name != null) 'variant_name': l.variant!.name,
          });
        }
        final updated = await api.updateOrder(
          orderId: editing.id,
          body: {
            'table_number': tableNumber,
            'table_id': tableId,
            'note': mergedNote,
            'total_cents': subtotal + tax,
            'order_type': _orderType.apiName,
            'items': stamped,
          },
        );
        await ref.read(localDbProvider).upsertOrderFromHost(updated);
        ref.read(cartProvider.notifier).clear();
        widget.onSubmitted?.call();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${updated.displayId}: updated — kitchen ticket reprinted',
            ),
          ),
        );
      } else {
        await ref
            .read(localDbProvider)
            .submitOrder(
              userId: session.userId!,
              lines: cart,
              tableNumber: tableNumber,
              tableId: tableId,
              customerName: mergedNote ?? '',
              taxBps: ref.read(taxBpsProvider),
              serviceChargeCents: 0,
              source: widget.orderSource,
              orderType: _orderType,
            );
        ref.read(cartProvider.notifier).clear();
        _table.clear();
        _customer.clear();
        setState(() {
          _orderType = OrderType.dineIn;
          _selectedTableId = null;
        });
        widget.onSubmitted?.call();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.orderSource == OrderSource.online
                  ? 'Online order placed'
                  : 'Order sent to kitchen',
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not submit: $e')));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _addProduct(Product product) async {
    if (product.variants.isEmpty) {
      ref.read(cartProvider.notifier).add(product);
      return;
    }
    final currency = ref.read(currencyProvider);
    final phone = MediaQuery.sizeOf(context).width < 600;
    late final _VariantPick? result;
    if (phone) {
      result = await showModalBottomSheet<_VariantPick>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) =>
            _SizePickerSheet(product: product, currency: currency),
      );
    } else {
      result = await showDialog<_VariantPick>(
        context: context,
        builder: (ctx) =>
            _SizePickerDialog(product: product, currency: currency),
      );
    }
    if (!mounted || result == null) return;
    for (var i = 0; i < result.qty; i++) {
      ref.read(cartProvider.notifier).add(product, variant: result.variant);
    }
  }

  @override
  Widget build(BuildContext context) {
    final products = ref
        .watch(productsProvider)
        .maybeWhen(data: (v) => v, orElse: () => <Product>[]);
    final cart = ref.watch(cartProvider);
    final taxBps = ref.watch(taxBpsProvider);
    final currency = ref.watch(currencyProvider);
    final floor = ref.watch(floorPlanProvider);
    final managed = ref
        .watch(categoriesProvider)
        .maybeWhen(data: (v) => v, orElse: () => <MenuCategory>[]);
    if (widget.editingOrder != null &&
        widget.editingOrder!.orderType == OrderType.dineIn &&
        _selectedTableId == null &&
        floor.tables.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _ensureEditingTable(floor));
      });
    }
    // Show all available catalog items in Products sort order; soft stock gate is at place-order.
    final available = products.where((p) => p.available).toList();
    final managedNames = [
      for (final c in [...managed]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder))) c.name,
    ];
    final extraCats = <String>{
      for (final p in available)
        if ((p.category ?? '').isNotEmpty && !managedNames.contains(p.category)) p.category!,
    }.toList()
      ..sort();
    final categories = [
      'All Items',
      ...managedNames,
      ...extraCats,
    ];
    final filtered = available.where((p) {
      final catOk =
          _category == 'All Items' || (p.category ?? 'Other') == _category;
      final q = _query.toLowerCase();
      final textOk =
          q.isEmpty ||
          p.name.toLowerCase().contains(q) ||
          (p.description ?? '').toLowerCase().contains(q);
      return catOk && textOk;
    }).toList();

    final subtotal = cart.fold(0, (sum, l) => sum + l.lineTotalCents);
    final tax = (subtotal * taxBps / 10000).round();
    final total = subtotal + tax;

    if (widget.compact) {
      return _waiterLayout(
        filtered: filtered,
        categories: categories,
        cart: cart,
        total: total,
        currency: currency,
        orderType: _orderType,
        floor: floor,
      );
    }

    final wide = MediaQuery.sizeOf(context).width >= 1100;
    int qtyFor(Product p) =>
        cart.where((l) => l.product.id == p.id).fold(0, (s, l) => s + l.qty);
    int countForCategory(String cat) {
      if (cat == 'All Items') return available.length;
      return available.where((p) => (p.category ?? 'Other') == cat).length;
    }

    final catalog = ColoredBox(
      color: AppColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.showPageTitle)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text,
                      ),
                    ),
                  ),
                  const Text(
                    'Tap an item to add. Sizes open a picker.',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      color: AppColors.textSubtle,
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: TextField(
              controller: _search,
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                hintText: 'Search menu items…',
                prefixIcon: Icon(Icons.search, size: 20),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _scrollableCategoryBar(
            height: 46,
            horizontalPadding: 24,
            thickness: 6,
            list: ListView.separated(
              controller: _categoryScroll,
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
              scrollDirection: Axis.horizontal,
              itemCount: categories.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final cat = categories[i];
                final selected = cat == _category;
                final label = cat == 'All Items' ? 'All' : cat;
                return Material(
                  color: selected ? AppColors.text : AppColors.surface,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    onTap: () => setState(() => _category = cat),
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: selected
                              ? AppColors.text
                              : AppColors.borderStrong,
                        ),
                      ),
                      child: Text(
                        '$label · ${countForCategory(cat)}',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: selected
                              ? Colors.white
                              : const Color(0xFF3F3F46),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 240,
                mainAxisSpacing: 16,
                crossAxisSpacing: 16,
                childAspectRatio: 0.78,
              ),
              itemCount: filtered.length,
              itemBuilder: (context, i) {
                final product = filtered[i];
                final inCart = qtyFor(product);
                return _MenuCard(
                  product: product,
                  currency: currency,
                  qtyInOrder: inCart,
                  onTap: () => _addProduct(product),
                );
              },
            ),
          ),
        ],
      ),
    );

    final cartPanel = _CartPanel(
      table: _table,
      customer: _customer,
      cart: cart,
      subtotal: subtotal,
      tax: tax,
      total: total,
      taxBps: taxBps,
      currency: currency,
      orderType: _orderType,
      floor: floor,
      selectedHallId: _selectedHallId,
      selectedTableId: _selectedTableId,
      submitting: _submitting,
      canSubmit:
          cart.isNotEmpty &&
          !_submitting &&
          (_orderType != OrderType.dineIn ||
              _selectedTableId != null ||
              (widget.editingOrder?.tableNumber?.isNotEmpty == true)),
      isOnline: widget.orderSource == OrderSource.online,
      isEditing: widget.editingOrder != null,
      lockedTableLabel: widget.editingOrder == null
          ? null
          : () {
              for (final t in floor.tables) {
                if (t.id == _selectedTableId) return t.label;
              }
              return widget.editingOrder?.tableNumber;
            }(),
      onClear: () {
        ref.read(cartProvider.notifier).clear();
        _customer.clear();
        _table.clear();
        setState(() {
          _selectedTableId = null;
          _orderType = OrderType.dineIn;
        });
      },
      onQty: (key, qty) => ref.read(cartProvider.notifier).setQty(key, qty),
      onOrderTypeChanged: (type) => setState(() {
        _orderType = type;
        if (widget.editingOrder != null) return;
        if (type != OrderType.dineIn) {
          _selectedTableId = null;
        }
      }),
      onHallChanged: (id) => setState(() {
        if (widget.editingOrder != null) return;
        _selectedHallId = id;
        _selectedTableId = null;
      }),
      onTableChanged: (id) {
        if (widget.editingOrder != null) return;
        setState(() => _selectedTableId = id);
      },
      onSubmit: _submit,
    );

    if (!wide) {
      return Column(
        children: [
          Expanded(child: catalog),
          SizedBox(height: 360, child: cartPanel),
        ],
      );
    }

    return Row(
      children: [
        Expanded(child: catalog),
        SizedBox(width: 380, child: cartPanel),
      ],
    );
  }

  String? _waiterTableSummary(FloorPlan floor) {
    if (_orderType != OrderType.dineIn) {
      final ref = _table.text.trim();
      return ref.isEmpty ? _orderType.label : '${_orderType.label} · $ref';
    }
    for (final t in floor.tables) {
      if (t.id == _selectedTableId) {
        String hallBit = '';
        for (final h in floor.halls) {
          if (h.id == t.hallId) {
            hallBit = '${h.name} ';
            break;
          }
        }
        return 'Dine in · $hallBit${t.name}';
      }
    }
    return 'Dine in';
  }

  Widget _waiterLayout({
    required List<Product> filtered,
    required List<String> categories,
    required List<CartLine> cart,
    required int total,
    required String currency,
    required OrderType orderType,
    required FloorPlan floor,
  }) {
    final width = MediaQuery.sizeOf(context).width;
    final phone = width < 600;
    int qtyFor(Product p) =>
        cart.where((l) => l.product.id == p.id).fold(0, (s, l) => s + l.qty);
    final itemCount = cart.fold(0, (s, l) => s + l.qty);
    final canSubmit =
        cart.isNotEmpty &&
        !_submitting &&
        (_orderType != OrderType.dineIn || _selectedTableId != null);

    if (phone && _showPhoneCart) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(() => _showPhoneCart = false);
        },
        child: _WaiterPhoneCart(
          table: _table,
          customer: _customer,
          cart: cart,
          total: total,
          currency: currency,
          orderType: orderType,
          floor: floor,
          selectedHallId: _selectedHallId,
          selectedTableId: _selectedTableId,
          submitting: _submitting,
          canSubmit: canSubmit,
          onBack: () => setState(() => _showPhoneCart = false),
          onClear: () {
            ref.read(cartProvider.notifier).clear();
            _customer.clear();
            _table.clear();
            setState(() {
              _selectedTableId = null;
              _orderType = OrderType.dineIn;
            });
          },
          onQty: (key, qty) => ref.read(cartProvider.notifier).setQty(key, qty),
          onOrderTypeChanged: (type) => setState(() {
            _orderType = type;
            if (type != OrderType.dineIn) _selectedTableId = null;
          }),
          onHallChanged: (id) => setState(() {
            _selectedHallId = id;
            _selectedTableId = null;
          }),
          onTableChanged: (id) => setState(() => _selectedTableId = id),
          onSubmit: () async {
            await _submit();
            if (mounted && ref.read(cartProvider).isEmpty) {
              setState(() => _showPhoneCart = false);
            }
          },
        ),
      );
    }

    final categoryBar = _scrollableCategoryBar(
      height: phone ? 44 : 48,
      horizontalPadding: phone ? 16 : 20,
      thickness: phone ? 4 : 6,
      list: ListView.separated(
        controller: _categoryScroll,
        padding: EdgeInsets.fromLTRB(phone ? 16 : 20, 0, phone ? 16 : 20, phone ? 8 : 10),
        scrollDirection: Axis.horizontal,
        itemCount: categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final cat = categories[i];
          final selected = cat == _category;
          final label = cat == 'All Items' ? 'All' : cat;
          return Material(
            color: selected ? AppColors.text : AppColors.surface,
            borderRadius: BorderRadius.circular(phone ? 18 : 20),
            child: InkWell(
              onTap: () => setState(() => _category = cat),
              borderRadius: BorderRadius.circular(phone ? 18 : 20),
              child: Container(
                height: phone ? 36 : 40,
                padding: EdgeInsets.symmetric(horizontal: phone ? 14 : 16),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(phone ? 18 : 20),
                  border: Border.all(
                    color: selected ? AppColors.text : AppColors.borderStrong,
                  ),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: phone ? 13 : 14,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : const Color(0xFF3F3F46),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );

    final catalog = ColoredBox(
      color: AppColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (phone) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                controller: _search,
                onChanged: (v) => setState(() => _query = v),
                decoration: const InputDecoration(
                  hintText: 'Search menu',
                  prefixIcon: Icon(Icons.search, size: 20),
                ),
              ),
            ),
            const SizedBox(height: 10),
            categoryBar,
          ] else ...[
            const SizedBox(height: 18),
            categoryBar,
          ],
          SizedBox(height: phone ? 12 : 14),
          Expanded(
            child: phone
                ? ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, i) {
                      final product = filtered[i];
                      return _WaiterPhoneTile(
                        product: product,
                        currency: currency,
                        qty: qtyFor(product),
                        onTap: () => _addProduct(product),
                      );
                    },
                  )
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: width >= 900 ? 3 : 2,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      childAspectRatio: 0.92,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (context, i) {
                      final product = filtered[i];
                      return _WaiterMenuTile(
                        product: product,
                        currency: currency,
                        qty: qtyFor(product),
                        onTap: () => _addProduct(product),
                      );
                    },
                  ),
          ),
        ],
      ),
    );

    final cartPanel = _WaiterSideCart(
      table: _table,
      cart: cart,
      total: total,
      currency: currency,
      orderType: orderType,
      floor: floor,
      selectedHallId: _selectedHallId,
      selectedTableId: _selectedTableId,
      submitting: _submitting,
      canSubmit: canSubmit,
      onQty: (key, qty) => ref.read(cartProvider.notifier).setQty(key, qty),
      onOrderTypeChanged: (type) => setState(() {
        _orderType = type;
        if (type != OrderType.dineIn) _selectedTableId = null;
      }),
      onHallChanged: (id) => setState(() {
        _selectedHallId = id;
        _selectedTableId = null;
      }),
      onTableChanged: (id) => setState(() => _selectedTableId = id),
      onSubmit: _submit,
    );

    if (!phone) {
      return Row(
        children: [
          Expanded(child: catalog),
          SizedBox(
            width: 340,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(left: BorderSide(color: AppColors.border)),
              ),
              child: cartPanel,
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        Expanded(child: catalog),
        if (itemCount > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Material(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(14),
              elevation: 6,
              shadowColor: AppColors.primary.withValues(alpha: 0.4),
              child: InkWell(
                onTap: () => setState(() => _showPhoneCart = true),
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  height: 60,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            '$itemCount',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'View order',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                _waiterTableSummary(floor) ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 12,
                                  color: Colors.white.withValues(alpha: 0.9),
                                ),
                              ),
                            ],
                          ),
                        ),
                        MoneyText(
                          total,
                          currency: currency,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _VariantPick {
  const _VariantPick({required this.variant, required this.qty});
  final ProductVariant variant;
  final int qty;
}

class _SizePickerSheet extends StatefulWidget {
  const _SizePickerSheet({required this.product, required this.currency});
  final Product product;
  final String currency;

  @override
  State<_SizePickerSheet> createState() => _SizePickerSheetState();
}

class _SizePickerSheetState extends State<_SizePickerSheet> {
  ProductVariant? _selected;
  int _qty = 1;

  @override
  void initState() {
    super.initState();
    _selected = widget.product.variants.isEmpty
        ? null
        : widget.product.variants.first;
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final currency = widget.currency;
    final selected = _selected;
    final lineTotal = selected == null ? 0 : selected.priceCents * _qty;
    final media = MediaQuery.of(context);
    final maxHeight = media.size.height * 0.88;

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          padding: EdgeInsets.fromLTRB(
            18,
            10,
            18,
            20 + media.padding.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: AppColors.borderStrong,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: 84,
                      height: 84,
                      child: ProductPhoto(product: product),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product.name,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Pick a size',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 13,
                            color: AppColors.textSubtle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Material(
                    color: const Color(0xFFF1EFEA),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Navigator.pop(context),
                      child: const SizedBox(
                        width: 40,
                        height: 40,
                        child: Icon(
                          Icons.close,
                          size: 16,
                          color: Color(0xFF3F3F46),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: product.variants.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final v = product.variants[i];
                    return _VariantOption(
                      label: v.name,
                      priceLabel: Money.format(v.priceCents, currency),
                      selected: selected?.id == v.id,
                      onTap: () => setState(() => _selected = v),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _SquareQtyBtn(
                    icon: Icons.remove,
                    onTap: _qty > 1 ? () => setState(() => _qty--) : null,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      '$_qty',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  _SquareQtyBtn(
                    icon: Icons.add,
                    onTap: () => setState(() => _qty++),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: selected == null
                          ? null
                          : () => Navigator.pop(
                              context,
                              _VariantPick(variant: selected, qty: _qty),
                            ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        backgroundColor: AppColors.primary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        'Add · ${Money.format(lineTotal, currency)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SizePickerDialog extends StatefulWidget {
  const _SizePickerDialog({required this.product, required this.currency});
  final Product product;
  final String currency;

  @override
  State<_SizePickerDialog> createState() => _SizePickerDialogState();
}

class _SizePickerDialogState extends State<_SizePickerDialog> {
  ProductVariant? _selected;
  int _qty = 1;

  @override
  void initState() {
    super.initState();
    _selected = widget.product.variants.isEmpty
        ? null
        : widget.product.variants.first;
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final currency = widget.currency;
    final selected = _selected;
    final lineTotal = selected == null ? 0 : selected.priceCents * _qty;
    final media = MediaQuery.of(context);
    const insetV = 24.0;
    final maxHeight = media.size.height - media.padding.vertical - (insetV * 2);

    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: insetV),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 460, maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
              ),
              child: SizedBox(
                width: double.infinity,
                height: 140,
                child: ProductPhoto(product: product),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 0),
              child: Text(
                product.name,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 8),
                itemCount: product.variants.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final v = product.variants[i];
                  return _VariantOption(
                    label: v.name,
                    priceLabel: Money.format(v.priceCents, currency),
                    selected: selected?.id == v.id,
                    onTap: () => setState(() => _selected = v),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 4, 22, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      _SquareQtyBtn(
                        icon: Icons.remove,
                        onTap: _qty > 1 ? () => setState(() => _qty--) : null,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          '$_qty',
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      _SquareQtyBtn(
                        icon: Icons.add,
                        onTap: () => setState(() => _qty++),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: selected == null
                              ? null
                              : () => Navigator.pop(
                                  context,
                                  _VariantPick(variant: selected, qty: _qty),
                                ),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                            backgroundColor: AppColors.primary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            'Add · ${Money.format(lineTotal, currency)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.w600,
                        color: AppColors.textMuted,
                      ),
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

class _VariantOption extends StatelessWidget {
  const _VariantOption({
    required this.label,
    required this.priceLabel,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String priceLabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primaryTint : AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.borderStrong,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? AppColors.primary
                        : const Color(0xFFCFCBC3),
                    width: selected ? 6 : 2,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 15,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: AppColors.text,
                  ),
                ),
              ),
              Text(
                priceLabel,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SquareQtyBtn extends StatelessWidget {
  const _SquareQtyBtn({required this.icon, this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 48,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.borderStrong),
          ),
          child: Icon(
            icon,
            size: 20,
            color: onTap == null ? AppColors.textSubtle : AppColors.text,
          ),
        ),
      ),
    );
  }
}

class _MenuCard extends StatelessWidget {
  const _MenuCard({
    required this.product,
    required this.currency,
    required this.onTap,
    this.qtyInOrder = 0,
  });

  final Product product;
  final String currency;
  final VoidCallback onTap;
  final int qtyInOrder;

  @override
  Widget build(BuildContext context) {
    final selected = qtyInOrder > 0;
    final sizeLabel = product.variants.isEmpty
        ? 'Single size'
        : '${product.variants.length} size${product.variants.length == 1 ? '' : 's'}';
    final priceLabel = product.variants.isEmpty
        ? Money.format(product.priceCents, currency)
        : 'from ${Money.format(product.displayPriceCents, currency)}';

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ProductPhoto(product: product),
                    if (selected)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '$qtyInOrder in order',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            sizeLabel,
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 13,
                              color: AppColors.textSubtle,
                            ),
                          ),
                        ),
                        Text(
                          priceLabel,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.text,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartPanel extends StatelessWidget {
  const _CartPanel({
    required this.table,
    required this.customer,
    required this.cart,
    required this.subtotal,
    required this.tax,
    required this.total,
    required this.taxBps,
    required this.currency,
    required this.orderType,
    required this.floor,
    required this.selectedHallId,
    required this.selectedTableId,
    required this.submitting,
    required this.canSubmit,
    required this.isOnline,
    this.isEditing = false,
    this.lockedTableLabel,
    required this.onClear,
    required this.onQty,
    required this.onOrderTypeChanged,
    required this.onHallChanged,
    required this.onTableChanged,
    required this.onSubmit,
  });

  final TextEditingController table;
  final TextEditingController customer;
  final List<CartLine> cart;
  final int subtotal;
  final int tax;
  final int total;
  final int taxBps;
  final String currency;
  final OrderType orderType;
  final FloorPlan floor;
  final String? selectedHallId;
  final String? selectedTableId;
  final bool submitting;
  final bool canSubmit;
  final bool isOnline;
  final bool isEditing;
  final String? lockedTableLabel;
  final VoidCallback onClear;
  final void Function(String key, int qty) onQty;
  final ValueChanged<OrderType> onOrderTypeChanged;
  final ValueChanged<String?> onHallChanged;
  final ValueChanged<String?> onTableChanged;
  final VoidCallback onSubmit;

  int get _itemCount => cart.fold(0, (s, l) => s + l.qty);

  String? get _placeHint {
    if (orderType != OrderType.dineIn) return 'Prints kitchen ticket';
    DiningTable? table;
    for (final t in floor.tables) {
      if (t.id == selectedTableId) {
        table = t;
        break;
      }
    }
    if (table == null) return 'Prints kitchen ticket';
    final hall = table.hallName;
    if (hall == null || hall.isEmpty)
      return 'Prints kitchen ticket · ${table.name}';
    return 'Prints kitchen ticket · ${table.name}, $hall';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(left: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isEditing
                            ? 'Edit order'
                            : isOnline
                            ? 'Online order'
                            : 'New order',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.w700,
                          fontSize: 18,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: cart.isEmpty && customer.text.isEmpty
                          ? null
                          : onClear,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        minimumSize: const Size(0, 36),
                      ),
                      child: const Text('Clear'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1EFEA),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      for (final type in OrderType.values)
                        Expanded(
                          child: _OrderTypeChip(
                            label: type.label,
                            selected: orderType == type,
                            onTap: () => onOrderTypeChanged(type),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (orderType == OrderType.dineIn)
                  isEditing
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 2,
                              child: InputDecorator(
                                decoration: _cartFieldDecoration(
                                  labelText: 'Table',
                                ),
                                child: Text(
                                  lockedTableLabel?.isNotEmpty == true
                                      ? lockedTableLabel!
                                      : '—',
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 3,
                              child: _cartCustomerField(
                                customer,
                                isOnline: isOnline,
                              ),
                            ),
                          ],
                        )
                      : _HallTableChips(
                          floor: floor,
                          selectedHallId: selectedHallId,
                          selectedTableId: selectedTableId,
                          allowOccupiedTableId: selectedTableId,
                          onHallChanged: onHallChanged,
                          onTableChanged: onTableChanged,
                          besideTable: _cartCustomerField(
                            customer,
                            isOnline: isOnline,
                          ),
                        )
                else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: table,
                          maxLength: ValidationLimits.tableNumber,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[A-Za-z0-9\- +]'),
                            ),
                          ],
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                          decoration: _cartFieldDecoration(
                            labelText: isOnline
                                ? 'Phone'
                                : orderType == OrderType.delivery
                                ? 'Address / phone'
                                : 'Ref',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: _cartCustomerField(customer, isOnline: isOnline),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          Expanded(
            child: cart.isEmpty
                ? const Center(
                    child: Text(
                      'Tap items to add them',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        color: AppColors.textSubtle,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    itemCount: cart.length,
                    itemBuilder: (context, i) {
                      final line = cart[i];
                      final variantBit = line.variant == null
                          ? Money.format(line.unitPriceCents, currency)
                          : '${line.variant!.name} · ${Money.format(line.unitPriceCents, currency)}';
                      return Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: const BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: Color(0xFFF0EEEA)),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    line.product.name,
                                    style: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    variantBit,
                                    style: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 12,
                                      color: AppColors.textSubtle,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            QtyStepper(
                              value: line.qty,
                              min: 0,
                              onChanged: (q) => onQty(line.lineKey, q),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 64,
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: MoneyText(
                                  line.lineTotalCents,
                                  currency: currency,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Items ($_itemCount)',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                    MoneyText(
                      subtotal,
                      currency: currency,
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                      color: AppColors.textMuted,
                    ),
                  ],
                ),
                if (taxBps > 0) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Tax (${(taxBps / 100).toStringAsFixed(0)}%)',
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                      MoneyText(
                        tax,
                        currency: currency,
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: AppColors.textMuted,
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                // Container(
                //   padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                //   decoration: BoxDecoration(
                //     color: AppColors.background,
                //     borderRadius: BorderRadius.circular(8),
                //   ),
                //   child: const Text(
                //     'Service and delivery charges are added at the Order booth before the bill prints.',
                //     style: TextStyle(
                //       fontFamily: 'Inter',
                //       fontSize: 12,
                //       color: AppColors.textSubtle,
                //     ),
                //   ),
                // ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: canSubmit ? onSubmit : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: Text(
                    submitting
                        ? 'Saving…'
                        : isEditing
                        ? 'Save & reprint kitchen · ${Money.format(total, currency)}'
                        : isOnline
                        ? 'Place online order · ${Money.format(total, currency)}'
                        : 'Place order · ${Money.format(total, currency)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ),
                if (_placeHint != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _placeHint!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      color: AppColors.textSubtle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Dense outlined fields for the cart / order slip panel.
InputDecoration _cartFieldDecoration({
  String? labelText,
  String? hintText,
  String? helperText,
  String? counterText = '',
}) {
  OutlineInputBorder border([
    Color color = AppColors.borderStrong,
    double width = 1,
  ]) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  return InputDecoration(
    labelText: labelText,
    hintText: hintText,
    helperText: helperText,
    counterText: counterText,
    isDense: true,
    filled: true,
    fillColor: AppColors.surface,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    labelStyle: const TextStyle(
      fontFamily: 'Inter',
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: AppColors.textMuted,
    ),
    hintStyle: const TextStyle(
      fontFamily: 'Inter',
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: AppColors.textSubtle,
    ),
    helperStyle: const TextStyle(
      fontFamily: 'Inter',
      fontSize: 11,
      color: AppColors.textSubtle,
    ),
    border: border(),
    enabledBorder: border(),
    disabledBorder: border(AppColors.border),
    focusedBorder: border(AppColors.primary, 1.5),
  );
}

Widget _cartCustomerField(
  TextEditingController customer, {
  bool isOnline = false,
}) {
  return TextField(
    controller: customer,
    maxLength: ValidationLimits.orderNote,
    style: const TextStyle(
      fontFamily: 'Inter',
      fontSize: 15,
      fontWeight: FontWeight.w500,
    ),
    decoration: _cartFieldDecoration(
      labelText: 'Name (optional)',
      hintText: isOnline ? 'Who called' : 'e.g. Ali',
    ),
  );
}

class _OrderTypeChip extends StatelessWidget {
  const _OrderTypeChip({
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
      borderRadius: BorderRadius.circular(7),
      elevation: selected ? 1 : 0,
      shadowColor: Colors.black26,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: SizedBox(
          height: 36,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? AppColors.text : AppColors.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HallTableChips extends StatelessWidget {
  const _HallTableChips({
    required this.floor,
    required this.selectedHallId,
    required this.selectedTableId,
    required this.onHallChanged,
    required this.onTableChanged,
    this.allowOccupiedTableId,
    this.besideTable,
  });

  final FloorPlan floor;
  final String? selectedHallId;
  final String? selectedTableId;
  final ValueChanged<String?> onHallChanged;
  final ValueChanged<String?> onTableChanged;
  final String? allowOccupiedTableId;

  /// Optional field shown beside the table dropdown (e.g. customer name).
  final Widget? besideTable;

  @override
  Widget build(BuildContext context) {
    final activeHalls = floor.halls.where((h) => h.active).toList();
    final hallId =
        selectedHallId ?? (activeHalls.isEmpty ? null : activeHalls.first.id);
    final tables = floor.tablesForHall(hallId, activeOnly: true);

    if (activeHalls.isEmpty) {
      return const Text(
        'No halls configured. Add halls & tables in Admin → Tables.',
        style: TextStyle(
          fontFamily: 'Inter',
          color: AppColors.danger,
          fontSize: 13,
        ),
      );
    }

    if (selectedHallId == null && hallId != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => onHallChanged(hallId),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Hall and free table',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textMuted,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final hall in activeHalls)
              _CompactChip(
                label: hall.name,
                selected: hall.id == hallId,
                height: 32,
                radius: 16,
                selectedBg: AppColors.text,
                selectedFg: Colors.white,
                onTap: () => onHallChanged(hall.id),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Builder(
          builder: (context) {
            final freeOrAllowed = tables
                .where(
                  (t) => isTableSelectable(
                    t,
                    allowOccupiedTableId: allowOccupiedTableId,
                  ),
                )
                .toList();
            final value = freeOrAllowed.any((t) => t.id == selectedTableId)
                ? selectedTableId
                : null;
            final tableField = DropdownButtonFormField<String>(
              value: value,
              isExpanded: true,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
              ),
              decoration: _cartFieldDecoration(
                labelText: 'Table',
                hintText: freeOrAllowed.isEmpty
                    ? 'No free tables'
                    : 'Select table',
              ),
              items: [
                for (final table in freeOrAllowed)
                  DropdownMenuItem(
                    value: table.id,
                    child: Text(
                      table.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
              onChanged: freeOrAllowed.isEmpty
                  ? null
                  : (id) {
                      if (id != null) onTableChanged(id);
                    },
            );
            if (besideTable == null) return tableField;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: tableField),
                const SizedBox(width: 8),
                Expanded(flex: 3, child: besideTable!),
              ],
            );
          },
        ),
        if (tables.isNotEmpty &&
            selectableTablesForHall(
              FloorPlan(halls: const [], tables: tables),
              null,
              allowOccupiedTableId: allowOccupiedTableId,
            ).isEmpty) ...[
          const SizedBox(height: 6),
          const Text(
            'All tables in this hall are occupied',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 11,
              color: AppColors.textSubtle,
            ),
          ),
        ],
      ],
    );
  }
}

/// Chip that hugs its label — avoids Container+alignment expanding to Wrap max width.
class _CompactChip extends StatelessWidget {
  const _CompactChip({
    required this.label,
    required this.selected,
    required this.height,
    required this.radius,
    required this.selectedBg,
    required this.selectedFg,
    this.onTap,
  });

  final String label;
  final bool selected;
  final double height;
  final double radius;
  final Color selectedBg;
  final Color selectedFg;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? selectedBg : AppColors.surface,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: height),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: selected ? selectedBg : AppColors.borderStrong,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: selected ? selectedFg : AppColors.text,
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

class _WaiterMenuTile extends StatelessWidget {
  const _WaiterMenuTile({
    required this.product,
    required this.currency,
    required this.qty,
    required this.onTap,
  });

  final Product product;
  final String currency;
  final int qty;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final priceLabel = product.variants.isEmpty
        ? Money.format(product.priceCents, currency)
        : 'from ${Money.format(product.displayPriceCents, currency)}';
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: qty > 0 ? AppColors.primary : AppColors.border,
              width: qty > 0 ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ProductPhoto(product: product),
                    if (qty > 0)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '$qty',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      priceLabel,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        color: AppColors.textSubtle,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WaiterPhoneTile extends StatelessWidget {
  const _WaiterPhoneTile({
    required this.product,
    required this.currency,
    required this.qty,
    required this.onTap,
  });

  final Product product;
  final String currency;
  final int qty;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final subtitle = product.variants.isEmpty
        ? Money.format(product.priceCents, currency)
        : '${product.variants.length} sizes · from ${Money.format(product.displayPriceCents, currency)}';
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: EdgeInsets.all(qty > 0 ? 9 : 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: qty > 0 ? AppColors.primary : AppColors.border,
              width: qty > 0 ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 72,
                  height: 72,
                  child: ProductPhoto(product: product),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        color: AppColors.textSubtle,
                      ),
                    ),
                    if (qty > 0) ...[
                      const SizedBox(height: 4),
                      Text(
                        '$qty in order',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primaryTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  '+',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WaiterSideCart extends StatelessWidget {
  const _WaiterSideCart({
    required this.table,
    required this.cart,
    required this.total,
    required this.currency,
    required this.orderType,
    required this.floor,
    required this.selectedHallId,
    required this.selectedTableId,
    required this.submitting,
    required this.canSubmit,
    required this.onQty,
    required this.onOrderTypeChanged,
    required this.onHallChanged,
    required this.onTableChanged,
    required this.onSubmit,
  });

  final TextEditingController table;
  final List<CartLine> cart;
  final int total;
  final String currency;
  final OrderType orderType;
  final FloorPlan floor;
  final String? selectedHallId;
  final String? selectedTableId;
  final bool submitting;
  final bool canSubmit;
  final void Function(String key, int qty) onQty;
  final ValueChanged<OrderType> onOrderTypeChanged;
  final ValueChanged<String?> onHallChanged;
  final ValueChanged<String?> onTableChanged;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFFF1EFEA),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                for (final type in OrderType.values)
                  Expanded(
                    child: _OrderTypeChip(
                      label: type.label,
                      selected: orderType == type,
                      onTap: () => onOrderTypeChanged(type),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (orderType == OrderType.dineIn)
            _HallTableChips(
              floor: floor,
              selectedHallId: selectedHallId,
              selectedTableId: selectedTableId,
              onHallChanged: onHallChanged,
              onTableChanged: onTableChanged,
            )
          else
            TextField(
              controller: table,
              maxLength: ValidationLimits.tableNumber,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\- +]')),
              ],
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
              decoration: _cartFieldDecoration(
                labelText: orderType == OrderType.delivery
                    ? 'Address / phone'
                    : 'Ref',
                hintText: 'Optional',
              ),
            ),
          const SizedBox(height: 10),
          Expanded(
            child: cart.isEmpty
                ? const Center(
                    child: Text(
                      'Tap items to add them',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        color: AppColors.textSubtle,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: cart.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 16, color: Color(0xFFF0EEEA)),
                    itemBuilder: (context, i) {
                      final line = cart[i];
                      final variantBit = line.variant?.name;
                      return Row(
                        children: [
                          SizedBox(
                            width: 28,
                            child: Text(
                              '${line.qty}×',
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              variantBit == null
                                  ? line.product.name
                                  : '${line.product.name} · $variantBit',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14,
                              ),
                            ),
                          ),
                          MoneyText(
                            line.lineTotalCents,
                            currency: currency,
                            fontSize: 14,
                          ),
                        ],
                      );
                    },
                  ),
          ),
          FilledButton(
            onPressed: canSubmit ? onSubmit : null,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              submitting
                  ? 'Placing…'
                  : cart.isEmpty
                  ? 'Select items'
                  : 'Place order · ${Money.format(total, currency)}',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
          ),
        ],
      ),
    );
  }
}

class _WaiterPhoneCart extends StatelessWidget {
  const _WaiterPhoneCart({
    required this.table,
    required this.customer,
    required this.cart,
    required this.total,
    required this.currency,
    required this.orderType,
    required this.floor,
    required this.selectedHallId,
    required this.selectedTableId,
    required this.submitting,
    required this.canSubmit,
    required this.onBack,
    required this.onClear,
    required this.onQty,
    required this.onOrderTypeChanged,
    required this.onHallChanged,
    required this.onTableChanged,
    required this.onSubmit,
  });

  final TextEditingController table;
  final TextEditingController customer;
  final List<CartLine> cart;
  final int total;
  final String currency;
  final OrderType orderType;
  final FloorPlan floor;
  final String? selectedHallId;
  final String? selectedTableId;
  final bool submitting;
  final bool canSubmit;
  final VoidCallback onBack;
  final VoidCallback onClear;
  final void Function(String key, int qty) onQty;
  final ValueChanged<OrderType> onOrderTypeChanged;
  final ValueChanged<String?> onHallChanged;
  final ValueChanged<String?> onTableChanged;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final itemCount = cart.fold(0, (s, l) => s + l.qty);

    return ColoredBox(
      color: AppColors.surface,
      child: Column(
        children: [
          SizedBox(
            height: 56,
            child: Row(
              children: [
                IconButton(
                  onPressed: onBack,
                  icon: const Icon(Icons.chevron_left, size: 28),
                  tooltip: 'Back to menu',
                ),
                const Expanded(
                  child: Text(
                    'Your order',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: cart.isEmpty && customer.text.isEmpty
                      ? null
                      : onClear,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    minimumSize: const Size(0, 40),
                  ),
                  child: const Text(
                    'Clear',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1EFEA),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      for (final type in OrderType.values)
                        Expanded(
                          child: _OrderTypeChip(
                            label: type.label,
                            selected: orderType == type,
                            onTap: () => onOrderTypeChanged(type),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (orderType == OrderType.dineIn)
                  _HallTableChips(
                    floor: floor,
                    selectedHallId: selectedHallId,
                    selectedTableId: selectedTableId,
                    onHallChanged: onHallChanged,
                    onTableChanged: onTableChanged,
                    besideTable: _cartCustomerField(customer),
                  )
                else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: table,
                          maxLength: ValidationLimits.tableNumber,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[A-Za-z0-9\- +]'),
                            ),
                          ],
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                          decoration: _cartFieldDecoration(
                            labelText: orderType == OrderType.delivery
                                ? 'Address / phone'
                                : 'Ref',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(flex: 3, child: _cartCustomerField(customer)),
                    ],
                  ),
                const SizedBox(height: 8),
                for (final line in cart)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: Color(0xFFF0EEEA)),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                line.product.name,
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                line.variant == null
                                    ? Money.format(
                                        line.unitPriceCents,
                                        currency,
                                      )
                                    : '${line.variant!.name} · ${Money.format(line.unitPriceCents, currency)}',
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 13,
                                  color: AppColors.textSubtle,
                                ),
                              ),
                            ],
                          ),
                        ),
                        QtyStepper(
                          value: line.qty,
                          min: 0,
                          onChanged: (q) => onQty(line.lineKey, q),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Items ($itemCount) · charges added at counter',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                    MoneyText(
                      total,
                      currency: currency,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: canSubmit ? onSubmit : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    submitting
                        ? 'Placing…'
                        : 'Place order · prints kitchen ticket',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
