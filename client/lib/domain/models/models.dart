import 'dart:convert';

class Money {
  static const symbols = {
    'PKR': 'Rs',
    'USD': r'$',
    'EUR': '€',
    'GBP': '£',
    'AED': 'AED',
    'SAR': 'SAR',
    'INR': '₹',
  };

  static String format(int cents, [String currency = 'PKR']) {
    final sign = cents < 0 ? '-' : '';
    final abs = cents.abs();
    final major = abs ~/ 100;
    final remainder = (abs % 100).toString().padLeft(2, '0');
    final amount = '$major.$remainder';
    final symbol = symbols[currency] ?? currency;
    if (currency == 'USD') return '$sign$symbol$amount';
    if (currency == 'EUR' || currency == 'GBP' || currency == 'INR') {
      return '$sign$symbol$amount';
    }
    return '$sign$symbol $amount';
  }

  /// Parses a decimal amount like "12.50" into cents.
  static int parseToCents(String raw) {
    final cleaned = raw.trim().replaceAll(',', '');
    if (cleaned.isEmpty) return 0;
    final value = double.tryParse(cleaned) ?? 0;
    if (value <= 0) return 0;
    return (value * 100).round();
  }
}

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.priceCents,
    required this.stockQty,
    this.category,
    this.description,
    this.imageUrl,
    this.available = true,
    this.trackQty = true,
    this.variants = const [],
    required this.updatedAt,
  });

  final String id;
  final String name;
  final int priceCents;
  final int stockQty;
  final String? category;
  final String? description;
  final String? imageUrl;
  final bool available;
  final bool trackQty;
  final List<ProductVariant> variants;
  final String updatedAt;

  int get displayPriceCents =>
      variants.isEmpty ? priceCents : variants.map((v) => v.priceCents).reduce((a, b) => a < b ? a : b);

  static bool _asBool(dynamic value, {bool fallback = true}) {
    if (value == null) return fallback;
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) return value == '1' || value.toLowerCase() == 'true';
    return fallback;
  }

  factory Product.fromJson(Map<String, dynamic> json) {
    final rawVariants = json['variants'];
    List<ProductVariant> variants = const [];
    if (rawVariants is String && rawVariants.isNotEmpty) {
      variants = (jsonDecode(rawVariants) as List<dynamic>)
          .map((e) => ProductVariant.fromJson(e as Map<String, dynamic>))
          .toList();
    } else if (rawVariants is List) {
      variants = rawVariants.map((e) => ProductVariant.fromJson(e as Map<String, dynamic>)).toList();
    }
    return Product(
      id: json['id'] as String,
      name: json['name'] as String,
      priceCents: (json['price_cents'] as num).toInt(),
      stockQty: (json['stock_qty'] as num?)?.toInt() ?? 0,
      category: json['category'] as String?,
      description: json['description'] as String?,
      imageUrl: json['image_url'] as String?,
      available: _asBool(json['available']),
      trackQty: _asBool(json['track_qty']),
      variants: variants,
      updatedAt: json['updated_at'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'price_cents': priceCents,
        'stock_qty': stockQty,
        'category': category,
        'description': description,
        'image_url': imageUrl,
        'available': available,
        'track_qty': trackQty,
        'variants': variants.map((v) => v.toJson()).toList(),
        'updated_at': updatedAt,
      };

  Product copyWith({int? stockQty, bool? available, String? updatedAt}) {
    return Product(
      id: id,
      name: name,
      priceCents: priceCents,
      stockQty: stockQty ?? this.stockQty,
      category: category,
      description: description,
      imageUrl: imageUrl,
      available: available ?? this.available,
      trackQty: trackQty,
      variants: variants,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class MenuCategory {
  const MenuCategory({
    required this.id,
    required this.name,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final int sortOrder;

  factory MenuCategory.fromJson(Map<String, dynamic> json) {
    return MenuCategory(
      id: json['id'] as String,
      name: json['name'] as String,
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
    );
  }
}

class ProductVariant {
  const ProductVariant({
    required this.id,
    required this.name,
    required this.priceCents,
  });

  final String id;
  final String name;
  final int priceCents;

  factory ProductVariant.fromJson(Map<String, dynamic> json) {
    return ProductVariant(
      id: json['id'] as String,
      name: json['name'] as String,
      priceCents: (json['price_cents'] as num).toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'price_cents': priceCents,
      };
}

class OrderItem {
  const OrderItem({
    required this.id,
    required this.orderId,
    required this.productId,
    required this.qty,
    required this.unitPriceCents,
    this.productName,
    this.variantName,
  });

  final String id;
  final String orderId;
  final String productId;
  final int qty;
  final int unitPriceCents;
  final String? productName;
  final String? variantName;

  int get lineTotalCents => qty * unitPriceCents;

  factory OrderItem.fromJson(Map<String, dynamic> json) {
    return OrderItem(
      id: json['id'] as String,
      orderId: (json['order_id'] as String?) ?? '',
      productId: json['product_id'] as String,
      qty: (json['qty'] as num).toInt(),
      unitPriceCents: (json['unit_price_cents'] as num).toInt(),
      productName: json['product_name'] as String?,
      variantName: json['variant_name'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'order_id': orderId,
        'product_id': productId,
        'qty': qty,
        'unit_price_cents': unitPriceCents,
        if (productName != null) 'product_name': productName,
        if (variantName != null) 'variant_name': variantName,
      };
}

class Order {
  const Order({
    required this.id,
    required this.placedByUserId,
    this.tableNumber,
    required this.status,
    required this.totalCents,
    this.serviceChargeCents = 0,
    this.note,
    required this.createdAt,
    this.cancelledAt,
    this.cancelledByUserId,
    this.syncedAt,
    this.placedByName,
    this.items = const [],
    this.source = OrderSource.tablet,
    this.displayNo,
  });

  final String id;
  final String placedByUserId;
  final String? tableNumber;
  final String status;
  final int totalCents;
  final int serviceChargeCents;
  final String? note;
  final String createdAt;
  final String? cancelledAt;
  final String? cancelledByUserId;
  final String? syncedAt;
  final String? placedByName;
  final List<OrderItem> items;
  final OrderSource source;
  final int? displayNo;

  bool get isCancelled => status == 'cancelled';
  bool get isOnline => source == OrderSource.online;
  String get displayId {
    if (displayNo == null || displayNo! < 1) return 'ODR-…';
    return 'ODR-${displayNo!.toString().padLeft(2, '0')}';
  }

  static int? _parseDisplayNo(Map<String, dynamic> json) {
    final raw = json['display_no'];
    if (raw is num) return raw.toInt();
    final code = json['display_id'] as String?;
    if (code == null) return null;
    final match = RegExp(r'(\d+)$').firstMatch(code);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  factory Order.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>? ?? [];
    return Order(
      id: json['id'] as String,
      placedByUserId: json['placed_by_user_id'] as String,
      tableNumber: json['table_number'] as String?,
      status: json['status'] as String,
      totalCents: (json['total_cents'] as num).toInt(),
      serviceChargeCents: (json['service_charge_cents'] as num?)?.toInt() ?? 0,
      note: json['note'] as String?,
      createdAt: json['created_at'] as String,
      cancelledAt: json['cancelled_at'] as String?,
      cancelledByUserId: json['cancelled_by_user_id'] as String?,
      syncedAt: json['synced_at'] as String?,
      placedByName: json['placed_by_name'] as String?,
      items: rawItems.map((e) => OrderItem.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
      source: OrderSource.fromName(json['source'] as String?),
      displayNo: _parseDisplayNo(json),
    );
  }
}

class StaffUser {
  const StaffUser({
    required this.id,
    required this.name,
    this.pinHash,
    required this.role,
    required this.active,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String? pinHash;
  final UserRole role;
  final bool active;
  final String createdAt;
  final String updatedAt;

  factory StaffUser.fromJson(Map<String, dynamic> json) {
    return StaffUser(
      id: json['id'] as String,
      name: json['name'] as String,
      pinHash: json['pin_hash'] as String?,
      role: UserRole.fromName(json['role'] as String? ?? 'waiter'),
      active: (json['active'] as num?)?.toInt() != 0,
      createdAt: json['created_at'] as String? ?? '',
      updatedAt: json['updated_at'] as String? ?? '',
    );
  }
}

class CartLine {
  const CartLine({
    required this.product,
    required this.qty,
    this.variant,
  });

  final Product product;
  final int qty;
  final ProductVariant? variant;

  String get lineKey => '${product.id}::${variant?.id ?? ''}';
  int get unitPriceCents => variant?.priceCents ?? product.priceCents;
  int get lineTotalCents => unitPriceCents * qty;
  String get displayName => variant == null ? product.name : '${product.name} (${variant!.name})';

  CartLine copyWith({int? qty}) => CartLine(product: product, qty: qty ?? this.qty, variant: variant);
}

class AnalyticsSummary {
  const AnalyticsSummary({
    required this.from,
    required this.to,
    required this.totalRevenueCents,
    required this.orderCount,
    required this.topProducts,
    required this.revenueByDay,
  });

  final String from;
  final String to;
  final int totalRevenueCents;
  final int orderCount;
  final List<TopProduct> topProducts;
  final List<DayRevenue> revenueByDay;

  factory AnalyticsSummary.fromJson(Map<String, dynamic> json) {
    return AnalyticsSummary(
      from: json['from'] as String,
      to: json['to'] as String,
      totalRevenueCents: json['total_revenue_cents'] as int,
      orderCount: json['order_count'] as int,
      topProducts: (json['top_products'] as List<dynamic>? ?? [])
          .map((e) => TopProduct.fromJson(e as Map<String, dynamic>))
          .toList(),
      revenueByDay: (json['revenue_by_day'] as List<dynamic>? ?? [])
          .map((e) => DayRevenue.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class TopProduct {
  const TopProduct({
    required this.productId,
    required this.name,
    required this.qtySold,
    required this.revenueCents,
  });

  final String productId;
  final String name;
  final int qtySold;
  final int revenueCents;

  factory TopProduct.fromJson(Map<String, dynamic> json) {
    return TopProduct(
      productId: json['product_id'] as String,
      name: json['name'] as String,
      qtySold: json['qty_sold'] as int,
      revenueCents: json['revenue_cents'] as int,
    );
  }
}

class DayRevenue {
  const DayRevenue({required this.day, required this.revenueCents, required this.orderCount});

  final String day;
  final int revenueCents;
  final int orderCount;

  factory DayRevenue.fromJson(Map<String, dynamic> json) {
    return DayRevenue(
      day: json['day'] as String,
      revenueCents: json['revenue_cents'] as int,
      orderCount: json['order_count'] as int,
    );
  }
}

class HostSettings {
  const HostSettings({
    required this.restaurantName,
    required this.customerPrinter,
    required this.kitchenPrinter,
    required this.taxBps,
    required this.currency,
    this.serviceChargeMode = ServiceChargeMode.manual,
    this.serviceChargeBps = 0,
    required this.lanIp,
    required this.port,
    this.lastSnapshotAt,
  });

  final String restaurantName;
  final String customerPrinter;
  final String kitchenPrinter;
  final int taxBps;
  final String currency;
  final ServiceChargeMode serviceChargeMode;
  final int serviceChargeBps;
  final String lanIp;
  final int port;
  final String? lastSnapshotAt;

  factory HostSettings.fromJson(Map<String, dynamic> json) {
    final network = json['network'] as Map<String, dynamic>? ?? {};
    final backup = json['backup'] as Map<String, dynamic>? ?? {};
    return HostSettings(
      restaurantName: json['restaurant_name'] as String? ?? 'TillSync',
      customerPrinter: json['customer_printer'] as String? ?? '',
      kitchenPrinter: json['kitchen_printer'] as String? ?? '',
      taxBps: json['tax_bps'] as int? ?? 0,
      currency: json['currency'] as String? ?? 'PKR',
      serviceChargeMode: ServiceChargeMode.fromName(json['service_charge_mode'] as String?),
      serviceChargeBps: (json['service_charge_bps'] as num?)?.toInt() ?? 0,
      lanIp: network['lan_ip'] as String? ?? '',
      port: network['port'] as int? ?? 3000,
      lastSnapshotAt: backup['last_snapshot_at'] as String?,
    );
  }
}

enum ServiceChargeMode {
  manual,
  fixed;

  static ServiceChargeMode fromName(String? name) => name == 'fixed' ? ServiceChargeMode.fixed : ServiceChargeMode.manual;
}

enum UserRole {
  admin,
  waiter;

  static UserRole fromName(String name) => name == 'admin' ? UserRole.admin : UserRole.waiter;
}

enum LinkState { connecting, online, offline }

class SyncSnapshot {
  const SyncSnapshot({
    required this.link,
    required this.pendingCount,
    required this.failedCount,
  });

  final LinkState link;
  final int pendingCount;
  final int failedCount;

  bool get isSynced => link == LinkState.online && pendingCount == 0 && failedCount == 0;
}

class DeviceSession {
  const DeviceSession({
    this.userId,
    this.name,
    this.role,
    this.hostBaseUrl,
  });

  final String? userId;
  final String? name;
  final UserRole? role;
  final String? hostBaseUrl;

  bool get isPaired => hostBaseUrl != null && hostBaseUrl!.isNotEmpty;
  bool get isLoggedIn => userId != null && role != null;

  DeviceSession copyWith({
    String? userId,
    String? name,
    UserRole? role,
    String? hostBaseUrl,
    bool clearUser = false,
    bool clearHost = false,
  }) {
    return DeviceSession(
      userId: clearUser ? null : (userId ?? this.userId),
      name: clearUser ? null : (name ?? this.name),
      role: clearUser ? null : (role ?? this.role),
      hostBaseUrl: clearHost ? null : (hostBaseUrl ?? this.hostBaseUrl),
    );
  }
}

class HostEndpoint {
  const HostEndpoint({required this.host, required this.port});

  final String host;
  final int port;

  String get baseUrl => 'http://$host:$port';
  String get wsUrl => 'ws://$host:$port/ws';
}

enum OrderSource {
  tablet,
  online;

  static OrderSource fromName(String? name) => name == 'online' ? OrderSource.online : OrderSource.tablet;
}

enum AdminSection { booth, menu, products, orders, analytics, users, settings }
