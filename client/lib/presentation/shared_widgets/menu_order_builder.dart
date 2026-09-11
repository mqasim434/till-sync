import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/models.dart';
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
  });

  final String title;
  final bool showPageTitle;
  final VoidCallback? onSubmitted;
  final OrderSource orderSource;
  final bool compact;

  @override
  ConsumerState<MenuOrderBuilder> createState() => _MenuOrderBuilderState();
}

class _MenuOrderBuilderState extends ConsumerState<MenuOrderBuilder> {
  final _search = TextEditingController();
  final _table = TextEditingController();
  final _customer = TextEditingController();
  final _serviceCharge = TextEditingController();
  String _query = '';
  String _category = 'All Items';
  bool _submitting = false;

  @override
  void dispose() {
    _search.dispose();
    _table.dispose();
    _customer.dispose();
    _serviceCharge.dispose();
    super.dispose();
  }

  int _serviceCents({
    required int subtotal,
    required ServiceChargeMode mode,
    required int serviceBps,
  }) {
    if (mode == ServiceChargeMode.fixed) {
      return (subtotal * serviceBps / 10000).round();
    }
    return Money.parseToCents(_serviceCharge.text);
  }

  Future<void> _submit() async {
    final cart = ref.read(cartProvider);
    final session = ref.read(sessionProvider);
    if (cart.isEmpty || session.userId == null || _submitting) return;
    final subtotal = cart.fold(0, (sum, l) => sum + l.lineTotalCents);
    final serviceCents = _serviceCents(
      subtotal: subtotal,
      mode: ref.read(serviceChargeModeProvider),
      serviceBps: ref.read(serviceChargeBpsProvider),
    );
    setState(() => _submitting = true);
    try {
      await ref.read(localDbProvider).submitOrder(
            userId: session.userId!,
            lines: cart,
            tableNumber: _table.text,
            customerName: _customer.text,
            taxBps: ref.read(taxBpsProvider),
            serviceChargeCents: serviceCents,
            source: widget.orderSource,
          );
      ref.read(cartProvider.notifier).clear();
      _table.clear();
      _customer.clear();
      _serviceCharge.clear();
      widget.onSubmitted?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.orderSource == OrderSource.online ? 'Online order placed' : 'Order sent to kitchen')),
      );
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
    final chosen = await showModalBottomSheet<ProductVariant>(
      context: context,
      builder: (context) {
        final currency = ref.read(currencyProvider);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Choose a variant', style: Theme.of(context).textTheme.titleMedium),
              ),
              for (final v in product.variants)
                ListTile(
                  title: Text(v.name),
                  trailing: Text(Money.format(v.priceCents, currency)),
                  onTap: () => Navigator.pop(context, v),
                ),
              const SizedBox(height: 8),
            ],
          ),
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
    final serviceMode = ref.watch(serviceChargeModeProvider);
    final serviceBps = ref.watch(serviceChargeBpsProvider);
    final managed = ref.watch(categoriesProvider).maybeWhen(data: (v) => v, orElse: () => <MenuCategory>[]);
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
    final service = _serviceCents(subtotal: subtotal, mode: serviceMode, serviceBps: serviceBps);
    final total = subtotal + tax + service;

    if (widget.compact) {
      return _waiterLayout(
        filtered: filtered,
        categories: categories,
        cart: cart,
        service: service,
        total: total,
        serviceMode: serviceMode,
        serviceBps: serviceBps,
        currency: currency,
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
      serviceCharge: _serviceCharge,
      cart: cart,
      subtotal: subtotal,
      tax: tax,
      service: service,
      total: total,
      taxBps: taxBps,
      serviceMode: serviceMode,
      serviceBps: serviceBps,
      currency: currency,
      submitting: _submitting,
      isOnline: widget.orderSource == OrderSource.online,
      onQty: (key, qty) => ref.read(cartProvider.notifier).setQty(key, qty),
      onServiceChanged: () => setState(() {}),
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
    required int service,
    required int total,
    required ServiceChargeMode serviceMode,
    required int serviceBps,
    required String currency,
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
      serviceCharge: _serviceCharge,
      cart: cart,
      service: service,
      total: total,
      serviceMode: serviceMode,
      serviceBps: serviceBps,
      currency: currency,
      submitting: _submitting,
      onQty: (key, qty) => ref.read(cartProvider.notifier).setQty(key, qty),
      onServiceChanged: () => setState(() {}),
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
    required this.serviceCharge,
    required this.cart,
    required this.subtotal,
    required this.tax,
    required this.service,
    required this.total,
    required this.taxBps,
    required this.serviceMode,
    required this.serviceBps,
    required this.currency,
    required this.submitting,
    required this.isOnline,
    required this.onQty,
    required this.onServiceChanged,
    required this.onSubmit,
  });

  final TextEditingController table;
  final TextEditingController customer;
  final TextEditingController serviceCharge;
  final List<CartLine> cart;
  final int subtotal;
  final int tax;
  final int service;
  final int total;
  final int taxBps;
  final ServiceChargeMode serviceMode;
  final int serviceBps;
  final String currency;
  final bool submitting;
  final bool isOnline;
  final void Function(String key, int qty) onQty;
  final VoidCallback onServiceChanged;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(isOnline ? 'Online order' : 'Current order', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: table,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\- +]'))],
                  decoration: InputDecoration(
                    labelText: isOnline ? 'Phone' : 'Table',
                    hintText: isOnline ? 'Optional' : 'E.G. 12',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: customer,
                  decoration: InputDecoration(
                    labelText: 'Customer Name',
                    hintText: isOnline ? 'Who called' : 'Optional',
                  ),
                ),
              ),
            ],
          ),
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
          if (serviceMode == ServiceChargeMode.manual)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: TextField(
                controller: serviceCharge,
                onChanged: (_) => onServiceChanged(),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: InputDecoration(
                  labelText: 'Service charges',
                  hintText: '0.00',
                  prefixText: '${Money.symbols[currency] ?? currency} ',
                  isDense: true,
                ),
              ),
            )
          else if (service > 0 || serviceBps > 0)
            _kv('Service (${(serviceBps / 100).toStringAsFixed(0)}%)', Money.format(service, currency)),
          const SizedBox(height: 8),
          _kv('Total', Money.format(total, currency), emphasis: true),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: cart.isEmpty || submitting ? null : onSubmit,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: Text(submitting ? 'Submitting…' : isOnline ? 'Place online order' : 'Submit Order'),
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
    required this.serviceCharge,
    required this.cart,
    required this.service,
    required this.total,
    required this.serviceMode,
    required this.serviceBps,
    required this.currency,
    required this.submitting,
    required this.onQty,
    required this.onServiceChanged,
    required this.onSubmit,
  });

  final TextEditingController table;
  final TextEditingController serviceCharge;
  final List<CartLine> cart;
  final int service;
  final int total;
  final ServiceChargeMode serviceMode;
  final int serviceBps;
  final String currency;
  final bool submitting;
  final void Function(String key, int qty) onQty;
  final VoidCallback onServiceChanged;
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
              TextField(
                controller: table,
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\- +]'))],
                decoration: const InputDecoration(
                  labelText: 'Table',
                  hintText: 'e.g. 12',
                  isDense: true,
                ),
              ),
              if (serviceMode == ServiceChargeMode.manual) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: serviceCharge,
                  onChanged: (_) => onServiceChanged(),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: InputDecoration(
                    labelText: 'Service charges',
                    hintText: '0.00',
                    prefixText: '${Money.symbols[currency] ?? currency} ',
                    isDense: true,
                  ),
                ),
              ],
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
                if (serviceMode == ServiceChargeMode.fixed && (service > 0 || serviceBps > 0)) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Service (${(serviceBps / 100).toStringAsFixed(0)}%): ${Money.format(service, currency)}',
                    style: const TextStyle(color: TillColors.muted, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ],
              ],
              const SizedBox(height: 10),
              FilledButton(
                onPressed: cart.isEmpty || submitting ? null : onSubmit,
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
