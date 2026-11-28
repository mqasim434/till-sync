import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/models.dart';
import '../../domain/validation_limits.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';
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
  String _query = '';
  String _category = 'All Items';
  OrderType _orderType = OrderType.dineIn;
  String? _selectedHallId;
  String? _selectedTableId;
  bool _submitting = false;
  bool _seededEdit = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _seedEditingOrder());
  }

  void _seedEditingOrder() {
    final order = widget.editingOrder;
    if (order == null || _seededEdit) return;
    _seededEdit = true;
    final products = ref.read(productsProvider).maybeWhen(data: (v) => v, orElse: () => <Product>[]);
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
        variant ??= ProductVariant(id: 'edit-$vn', name: vn, priceCents: item.unitPriceCents);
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
    super.dispose();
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
      if (_selectedTableId == null && (tableNumber == null || tableNumber.isEmpty)) {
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
    } else if (_orderType == OrderType.delivery && (tableNumber == null || tableNumber.isEmpty)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.orderSource == OrderSource.online ? 'Enter customer phone' : 'Enter delivery details',
          ),
        ),
      );
      return;
    }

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
            'note': customerNote,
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
          SnackBar(content: Text('${updated.displayId}: updated — kitchen ticket reprinted')),
        );
      } else {
        await ref.read(localDbProvider).submitOrder(
              userId: session.userId!,
              lines: cart,
              tableNumber: tableNumber,
              tableId: tableId,
              customerName: customerNote ?? '',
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
          SnackBar(content: Text(widget.orderSource == OrderSource.online ? 'Online order placed' : 'Order sent to kitchen')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not submit: $e')));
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
    final chosen = await showDialog<ProductVariant>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(product.name),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Choose a variant',
                    style: TextStyle(color: TillColors.muted, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  for (final v in product.variants)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(v.name),
                      trailing: Text(
                        Money.format(v.priceCents, currency),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      onTap: () => Navigator.pop(context, v),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );
    if (chosen != null) {
      ref.read(cartProvider.notifier).add(product, variant: chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(productsProvider).maybeWhen(data: (v) => v, orElse: () => <Product>[]);
    final cart = ref.watch(cartProvider);
    final taxBps = ref.watch(taxBpsProvider);
    final currency = ref.watch(currencyProvider);
    final floor = ref.watch(floorPlanProvider);
    final managed = ref.watch(categoriesProvider).maybeWhen(data: (v) => v, orElse: () => <MenuCategory>[]);
    if (widget.editingOrder != null &&
        widget.editingOrder!.orderType == OrderType.dineIn &&
        _selectedTableId == null &&
        floor.tables.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _ensureEditingTable(floor));
      });
    }
    final available = products.where((p) => p.available && (!p.trackQty || p.stockQty > 0)).toList();
    final categories = [
      'All Items',
      ...{...managed.map((c) => c.name), for (final p in available) if ((p.category ?? '').isNotEmpty) p.category!},
    ];
    final filtered = available.where((p) {
      final catOk = _category == 'All Items' || (p.category ?? 'Other') == _category;
      final q = _query.toLowerCase();
      final textOk = q.isEmpty || p.name.toLowerCase().contains(q) || (p.description ?? '').toLowerCase().contains(q);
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

    final catalog = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showPageTitle)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Text(
              widget.title,
              style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w700, letterSpacing: -0.72, height: 44 / 36),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: TextField(
            controller: _search,
            onChanged: (v) => setState(() => _query = v),
            decoration: const InputDecoration(
              hintText: 'Search menu items...',
              prefixIcon: Icon(Icons.search),
            ),
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 40,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            scrollDirection: Axis.horizontal,
            itemCount: categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final cat = categories[i];
              final selected = cat == _category;
              return ChoiceChip(
                label: Text(cat),
                selected: selected,
                onSelected: (_) => setState(() => _category = cat),
                selectedColor: TillColors.ink,
                labelStyle: TextStyle(
                  color: selected ? Colors.white : TillColors.text,
                  fontWeight: FontWeight.w600,
                ),
                backgroundColor: Colors.white,
                side: const BorderSide(color: Color(0x80C6C6CD)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: MediaQuery.sizeOf(context).width >= 1400
                  ? 3
                  : MediaQuery.sizeOf(context).width >= 900
                      ? 2
                      : 1,
              mainAxisSpacing: 16,
              crossAxisSpacing: 16,
              childAspectRatio: 0.92,
            ),
            itemCount: filtered.length,
            itemBuilder: (context, i) => _MenuCard(
              product: filtered[i],
              currency: currency,
              onTap: () => _addProduct(filtered[i]),
            ),
          ),
        ),
      ],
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
      canSubmit: cart.isNotEmpty &&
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
          SizedBox(height: 320, child: cartPanel),
        ],
      );
    }

    return Row(
      children: [
        Expanded(child: catalog),
        SizedBox(width: 360, child: cartPanel),
      ],
    );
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
    final cols = width >= 900 ? 3 : 2;
    int qtyFor(Product p) => cart.where((l) => l.product.id == p.id).fold(0, (s, l) => s + l.qty);

    final catalog = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: TextField(
            controller: _search,
            onChanged: (v) => setState(() => _query = v),
            decoration: const InputDecoration(
              hintText: 'Search menu',
              prefixIcon: Icon(Icons.search),
              isDense: true,
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 36,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            scrollDirection: Axis.horizontal,
            itemCount: categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final cat = categories[i];
              final selected = cat == _category;
              return ChoiceChip(
                label: Text(cat),
                selected: selected,
                onSelected: (_) => setState(() => _category = cat),
                selectedColor: TillColors.ink,
                labelStyle: TextStyle(
                  color: selected ? Colors.white : TillColors.text,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
                backgroundColor: Colors.white,
                side: const BorderSide(color: Color(0x80C6C6CD)),
                visualDensity: VisualDensity.compact,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.82,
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
    );

    final cartPanel = _WaiterCart(
      table: _table,
      cart: cart,
      total: total,
      currency: currency,
      orderType: orderType,
      floor: floor,
      selectedHallId: _selectedHallId,
      selectedTableId: _selectedTableId,
      submitting: _submitting,
      canSubmit: cart.isNotEmpty && !_submitting && (_orderType != OrderType.dineIn || _selectedTableId != null),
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

    final landscape = width >= 800;
    if (landscape) {
      return Row(
        children: [
          Expanded(flex: 3, child: catalog),
          SizedBox(
            width: 320,
            child: ColoredBox(
              color: Colors.white,
              child: Column(
                children: [
                  const Spacer(),
                  cartPanel,
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        Expanded(child: catalog),
        cartPanel,
      ],
    );
  }
}

class _MenuCard extends StatelessWidget {
  const _MenuCard({required this.product, required this.currency, required this.onTap});

  final Product product;
  final String currency;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final priceLabel = product.variants.isEmpty
        ? Money.format(product.priceCents, currency)
        : 'from ${Money.format(product.displayPriceCents, currency)}';
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ProductPhoto(product: product),
                  Positioned(
                    top: 12,
                    right: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      color: Colors.white,
                      child: Text(
                        priceLabel,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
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
                  Text(product.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  const SizedBox(height: 4),
                  Text(
                    product.description ?? product.category ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: TillColors.muted, fontSize: 13, height: 1.3),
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
  final void Function(String key, int qty) onQty;
  final ValueChanged<OrderType> onOrderTypeChanged;
  final ValueChanged<String?> onHallChanged;
  final ValueChanged<String?> onTableChanged;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(isEditing ? 'Edit order' : isOnline ? 'Online order' : 'Current order', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
          const SizedBox(height: 12),
          SegmentedButton<OrderType>(
            segments: const [
              ButtonSegment(value: OrderType.dineIn, label: Text('Dine in')),
              ButtonSegment(value: OrderType.takeaway, label: Text('Takeaway')),
              ButtonSegment(value: OrderType.delivery, label: Text('Delivery')),
            ],
            selected: {orderType},
            onSelectionChanged: (set) => onOrderTypeChanged(set.first),
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
          ),
          const SizedBox(height: 12),
          if (orderType == OrderType.dineIn)
            isEditing
                ? InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Table',
                      helperText: 'Table stays on this order while editing',
                    ),
                    child: Text(
                      lockedTableLabel?.isNotEmpty == true ? lockedTableLabel! : '—',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                    ),
                  )
                : _TableSelectors(
                    floor: floor,
                    selectedHallId: selectedHallId,
                    selectedTableId: selectedTableId,
                    allowOccupiedTableId: selectedTableId,
                    onHallChanged: onHallChanged,
                    onTableChanged: onTableChanged,
                  )
          else
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: table,
                    maxLength: ValidationLimits.tableNumber,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\- +]'))],
                    decoration: InputDecoration(
                      labelText: isOnline
                          ? 'Phone'
                          : orderType == OrderType.delivery
                              ? 'Address / phone'
                              : 'Ref',
                      hintText: isOnline ? 'Optional' : 'Optional',
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: customer,
                    maxLength: ValidationLimits.orderNote,
                    decoration: InputDecoration(
                      labelText: 'Customer Name',
                      hintText: isOnline ? 'Who called' : 'Optional',
                      counterText: '',
                    ),
                  ),
                ),
              ],
            ),
          if (orderType == OrderType.dineIn) ...[
            const SizedBox(height: 8),
            TextField(
              controller: customer,
              maxLength: ValidationLimits.orderNote,
              decoration: InputDecoration(
                labelText: 'Customer Name',
                hintText: isOnline ? 'Who called' : 'Optional',
                counterText: '',
              ),
            ),
          ],
          const SizedBox(height: 16),
          Expanded(
            child: cart.isEmpty
                ? const Center(child: Text('Tap items to add them', style: TextStyle(color: TillColors.muted)))
                : ListView.separated(
                    itemCount: cart.length,
                    separatorBuilder: (_, __) => const Divider(height: 20),
                    itemBuilder: (context, i) {
                      final line = cart[i];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(line.displayName, style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text(Money.format(line.unitPriceCents, currency), style: const TextStyle(color: TillColors.muted, fontSize: 12)),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              _qtyBtn(Icons.remove, () => onQty(line.lineKey, line.qty - 1)),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                child: Text('${line.qty}', style: const TextStyle(fontWeight: FontWeight.w700)),
                              ),
                              _qtyBtn(Icons.add, () => onQty(line.lineKey, line.qty + 1)),
                              const Spacer(),
                              Text(Money.format(line.lineTotalCents, currency), style: const TextStyle(fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
          ),
          const Divider(),
          _kv('Subtotal', Money.format(subtotal, currency)),
          if (taxBps > 0) _kv('Tax (${(taxBps / 100).toStringAsFixed(0)}%)', Money.format(tax, currency)),
          const SizedBox(height: 4),
          Text(
            'Service / delivery charges are added at the Order booth before printing.',
            style: TextStyle(color: TillColors.muted, fontSize: 11, height: 1.3),
          ),
          const SizedBox(height: 8),
          _kv('Total', Money.format(total, currency), emphasis: true),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: canSubmit ? onSubmit : null,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: Text(
              submitting
                  ? 'Saving…'
                  : isEditing
                      ? 'Save & reprint kitchen'
                      : isOnline
                          ? 'Place online order'
                          : 'Submit Order',
            ),
          ),
        ],
      ),
    );
  }

  Widget _qtyBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          border: Border.all(color: Color(0x80C6C6CD)),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Icon(icon, size: 16),
      ),
    );
  }

  Widget _kv(String k, String v, {bool emphasis = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(k, style: TextStyle(color: TillColors.muted, fontWeight: emphasis ? FontWeight.w700 : FontWeight.w500)),
          const Spacer(),
          Text(v, style: TextStyle(fontWeight: emphasis ? FontWeight.w800 : FontWeight.w600, fontSize: emphasis ? 20 : 14)),
        ],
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
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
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
                      child: CircleAvatar(
                        radius: 14,
                        backgroundColor: TillColors.primary,
                        child: Text(
                          '$qty',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  const SizedBox(height: 2),
                  Text(priceLabel, style: const TextStyle(color: TillColors.muted, fontSize: 12, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WaiterCart extends StatelessWidget {
  const _WaiterCart({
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
    return Material(
      color: Colors.white,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<OrderType>(
                segments: const [
                  ButtonSegment(value: OrderType.dineIn, label: Text('Dine in')),
                  ButtonSegment(value: OrderType.takeaway, label: Text('Takeaway')),
                  ButtonSegment(value: OrderType.delivery, label: Text('Delivery')),
                ],
                selected: {orderType},
                onSelectionChanged: (set) => onOrderTypeChanged(set.first),
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
              ),
              const SizedBox(height: 8),
              if (orderType == OrderType.dineIn)
                _TableSelectors(
                  floor: floor,
                  selectedHallId: selectedHallId,
                  selectedTableId: selectedTableId,
                  dense: true,
                  onHallChanged: onHallChanged,
                  onTableChanged: onTableChanged,
                )
              else
                TextField(
                  controller: table,
                  maxLength: ValidationLimits.tableNumber,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\- +]'))],
                  decoration: InputDecoration(
                    labelText: orderType == OrderType.delivery ? 'Address / phone' : 'Ref',
                    hintText: 'Optional',
                    isDense: true,
                    counterText: '',
                  ),
                ),
              if (cart.isNotEmpty) ...[
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 140),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: cart.length,
                    separatorBuilder: (_, __) => const Divider(height: 12),
                    itemBuilder: (context, i) {
                      final line = cart[i];
                      return Row(
                        children: [
                          Expanded(
                            child: Text(
                              line.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                            ),
                          ),
                          _qtyBtn(Icons.remove, () => onQty(line.lineKey, line.qty - 1)),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text('${line.qty}', style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          _qtyBtn(Icons.add, () => onQty(line.lineKey, line.qty + 1)),
                          const SizedBox(width: 8),
                          Text(Money.format(line.lineTotalCents, currency), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                        ],
                      );
                    },
                  ),
                ),
              ],
              const SizedBox(height: 10),
              FilledButton(
                onPressed: canSubmit ? onSubmit : null,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                child: Text(
                  submitting
                      ? 'Placing…'
                      : cart.isEmpty
                          ? 'Select items'
                          : 'Place order  ·  ${Money.format(total, currency)}',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _qtyBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0x80C6C6CD)),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Icon(icon, size: 16),
      ),
    );
  }
}

class _TableSelectors extends StatelessWidget {
  const _TableSelectors({
    required this.floor,
    required this.selectedHallId,
    required this.selectedTableId,
    required this.onHallChanged,
    required this.onTableChanged,
    this.allowOccupiedTableId,
    this.dense = false,
  });

  final FloorPlan floor;
  final String? selectedHallId;
  final String? selectedTableId;
  final ValueChanged<String?> onHallChanged;
  final ValueChanged<String?> onTableChanged;
  final String? allowOccupiedTableId;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final activeHalls = floor.halls.where((h) => h.active).toList();
    final hallId = selectedHallId ?? (activeHalls.isEmpty ? null : activeHalls.first.id);
    final tables = floor
        .tablesForHall(hallId, activeOnly: true)
        .where(
          (t) =>
              !t.occupied ||
              t.id == allowOccupiedTableId ||
              t.occupiedByOrderId == allowOccupiedTableId,
        )
        .toList();

    if (activeHalls.isEmpty) {
      return Text(
        'No halls configured. Add halls & tables in Admin → Tables.',
        style: TextStyle(color: TillColors.danger, fontSize: dense ? 12 : 13),
      );
    }

    if (selectedHallId == null && hallId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onHallChanged(hallId));
    }

    return Column(
      children: [
        DropdownButtonFormField<String>(
          value: hallId,
          isExpanded: true,
          decoration: InputDecoration(labelText: 'Hall', isDense: dense),
          items: [
            for (final hall in activeHalls)
              DropdownMenuItem(value: hall.id, child: Text(hall.name, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: onHallChanged,
        ),
        SizedBox(height: dense ? 8 : 12),
        DropdownButtonFormField<String>(
          value: tables.any((t) => t.id == selectedTableId) ? selectedTableId : null,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: 'Table',
            isDense: dense,
            helperText: dense ? null : 'Only free tables are listed',
          ),
          items: [
            for (final table in tables)
              DropdownMenuItem(
                value: table.id,
                child: Text(table.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: onTableChanged,
        ),
      ],
    );
  }
}
