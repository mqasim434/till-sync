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
  /// Empty / invalid input returns `null` (use for required fields).
  static int? tryParseToCents(String raw) {
    final cleaned = raw.trim().replaceAll(',', '');
    if (cleaned.isEmpty) return null;
    final value = double.tryParse(cleaned);
    if (value == null || value.isNaN || value.isInfinite || value < 0) return null;
    return (value * 100).round();
  }

  /// Parses a decimal amount like "12.50" into cents. Empty/invalid → 0.
  static int parseToCents(String raw) => tryParseToCents(raw) ?? 0;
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
    this.station,
  });

  final String id;
  final String name;
  final int sortOrder;
  final String? station;

  factory MenuCategory.fromJson(Map<String, dynamic> json) {
    return MenuCategory(
      id: json['id'] as String,
      name: json['name'] as String,
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      station: json['station'] as String?,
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
    final id = json['id']?.toString() ?? '';
    final productId = json['product_id']?.toString() ?? '';
    if (id.isEmpty || productId.isEmpty) {
      throw FormatException('OrderItem JSON missing id/product_id');
    }
    return OrderItem(
      id: id,
      orderId: json['order_id']?.toString() ?? '',
      productId: productId,
      qty: (json['qty'] as num?)?.toInt() ?? 0,
      unitPriceCents: (json['unit_price_cents'] as num?)?.toInt() ?? 0,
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
    this.tableId,
    required this.status,
    required this.totalCents,
    this.serviceChargeCents = 0,
    this.note,
    required this.createdAt,
    this.cancelledAt,
    this.cancelledByUserId,
    this.syncedAt,
    this.printedAt,
    this.placedByName,
    this.items = const [],
    this.source = OrderSource.tablet,
    this.orderType = OrderType.dineIn,
    this.paymentStatus = PaymentStatus.unpaid,
    this.paidAt,
    this.displayNo,
    this.kitchenStatus = KitchenStatus.queued,
    this.kitchenStartedAt,
    this.kitchenReadyAt,
    this.kitchenServedAt,
  });

  final String id;
  final String placedByUserId;
  final String? tableNumber;
  final String? tableId;
  final String status;
  final int totalCents;
  final int serviceChargeCents;
  final String? note;
  final String createdAt;
  final String? cancelledAt;
  final String? cancelledByUserId;
  final String? syncedAt;
  final String? printedAt;
  final String? placedByName;
  final List<OrderItem> items;
  final OrderSource source;
  final OrderType orderType;
  final PaymentStatus paymentStatus;
  final String? paidAt;
  final int? displayNo;
  final KitchenStatus kitchenStatus;
  final String? kitchenStartedAt;
  final String? kitchenReadyAt;
  final String? kitchenServedAt;

  bool get isCancelled => status == 'cancelled';
  bool get isOnline => source == OrderSource.online;
  bool get isBillPrinted => printedAt != null && printedAt!.isNotEmpty;
  bool get isPaid => paymentStatus == PaymentStatus.paid;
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
    final id = json['id']?.toString() ?? '';
    if (id.isEmpty) {
      throw FormatException('Order JSON missing id');
    }
    final items = <OrderItem>[];
    for (final e in rawItems) {
      if (e is! Map) continue;
      try {
        items.add(OrderItem.fromJson(Map<String, dynamic>.from(e)));
      } catch (_) {
        // Skip bad lines so one corrupt item cannot crash the whole sync.
      }
    }
    String? optStr(dynamic v) {
      if (v == null) return null;
      final s = v.toString();
      return s.isEmpty ? null : s;
    }

    return Order(
      id: id,
      placedByUserId: json['placed_by_user_id']?.toString() ?? '',
      tableNumber: optStr(json['table_number']),
      tableId: optStr(json['table_id']),
      status: json['status']?.toString() ?? 'placed',
      totalCents: (json['total_cents'] as num?)?.toInt() ?? 0,
      serviceChargeCents: (json['service_charge_cents'] as num?)?.toInt() ?? 0,
      note: optStr(json['note']),
      createdAt: json['created_at']?.toString() ?? DateTime.now().toUtc().toIso8601String(),
      cancelledAt: optStr(json['cancelled_at']),
      cancelledByUserId: optStr(json['cancelled_by_user_id']),
      syncedAt: optStr(json['synced_at']),
      printedAt: optStr(json['printed_at']),
      placedByName: optStr(json['placed_by_name']),
      items: items,
      source: OrderSource.fromName(optStr(json['source'])),
      orderType: OrderType.fromName(optStr(json['order_type'])),
      paymentStatus: PaymentStatus.fromName(optStr(json['payment_status'])),
      paidAt: optStr(json['paid_at']),
      displayNo: _parseDisplayNo(json),
      kitchenStatus: KitchenStatus.fromName(optStr(json['kitchen_status'])),
      kitchenStartedAt: optStr(json['kitchen_started_at']),
      kitchenReadyAt: optStr(json['kitchen_ready_at']),
      kitchenServedAt: optStr(json['kitchen_served_at']),
    );
  }

  Order copyWith({
    KitchenStatus? kitchenStatus,
    String? kitchenStartedAt,
    String? kitchenReadyAt,
    String? kitchenServedAt,
    List<OrderItem>? items,
  }) {
    return Order(
      id: id,
      placedByUserId: placedByUserId,
      tableNumber: tableNumber,
      tableId: tableId,
      status: status,
      totalCents: totalCents,
      serviceChargeCents: serviceChargeCents,
      note: note,
      createdAt: createdAt,
      cancelledAt: cancelledAt,
      cancelledByUserId: cancelledByUserId,
      syncedAt: syncedAt,
      printedAt: printedAt,
      placedByName: placedByName,
      items: items ?? this.items,
      source: source,
      orderType: orderType,
      paymentStatus: paymentStatus,
      paidAt: paidAt,
      displayNo: displayNo,
      kitchenStatus: kitchenStatus ?? this.kitchenStatus,
      kitchenStartedAt: kitchenStartedAt ?? this.kitchenStartedAt,
      kitchenReadyAt: kitchenReadyAt ?? this.kitchenReadyAt,
      kitchenServedAt: kitchenServedAt ?? this.kitchenServedAt,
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
    this.allowedModules,
  });

  final String id;
  final String name;
  final String? pinHash;
  final UserRole role;
  final bool active;
  final String createdAt;
  final String updatedAt;

  /// Null = role default (all licensed modules). Empty = none except Settings for admin.
  final List<String>? allowedModules;

  factory StaffUser.fromJson(Map<String, dynamic> json) {
    List<String>? allowed;
    final raw = json['allowed_modules'];
    if (raw is List) {
      allowed = raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    }
    return StaffUser(
      id: json['id'] as String,
      name: json['name'] as String,
      pinHash: json['pin_hash'] as String?,
      role: UserRole.fromName(json['role'] as String? ?? 'waiter'),
      active: (json['active'] as num?)?.toInt() != 0,
      createdAt: json['created_at'] as String? ?? '',
      updatedAt: json['updated_at'] as String? ?? '',
      allowedModules: allowed,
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
      from: json['from'] as String? ?? '',
      to: json['to'] as String? ?? '',
      totalRevenueCents: (json['total_revenue_cents'] as num?)?.toInt() ?? 0,
      orderCount: (json['order_count'] as num?)?.toInt() ?? 0,
      topProducts: (json['top_products'] as List<dynamic>? ?? [])
          .map((e) => TopProduct.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      revenueByDay: (json['revenue_by_day'] as List<dynamic>? ?? [])
          .map((e) => DayRevenue.fromJson(Map<String, dynamic>.from(e as Map)))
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
      productId: json['product_id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      qtySold: (json['qty_sold'] as num?)?.toInt() ?? 0,
      revenueCents: (json['revenue_cents'] as num?)?.toInt() ?? 0,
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
      day: json['day'] as String? ?? '',
      revenueCents: (json['revenue_cents'] as num?)?.toInt() ?? 0,
      orderCount: (json['order_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class DailyReportProduct {
  const DailyReportProduct({
    required this.productId,
    required this.name,
    this.variantName,
    required this.qtySold,
    required this.revenueCents,
  });

  final String productId;
  final String name;
  final String? variantName;
  final int qtySold;
  final int revenueCents;

  String get displayName {
    final v = variantName?.trim();
    if (v == null || v.isEmpty) return name;
    return '$name ($v)';
  }

  factory DailyReportProduct.fromJson(Map<String, dynamic> json) {
    return DailyReportProduct(
      productId: json['product_id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Unknown item',
      variantName: json['variant_name']?.toString(),
      qtySold: (json['qty_sold'] as num?)?.toInt() ?? 0,
      revenueCents: (json['revenue_cents'] as num?)?.toInt() ?? 0,
    );
  }
}

class DailyReport {
  const DailyReport({
    required this.date,
    required this.orderCount,
    required this.totalSaleCents,
    required this.itemsSubtotalCents,
    required this.serviceChargeCents,
    required this.deliveryChargeCents,
    required this.products,
  });

  final String date;
  final int orderCount;
  final int totalSaleCents;
  final int itemsSubtotalCents;
  final int serviceChargeCents;
  final int deliveryChargeCents;
  final List<DailyReportProduct> products;

  int get totalQty => products.fold(0, (sum, p) => sum + p.qtySold);

  factory DailyReport.fromJson(Map<String, dynamic> json) {
    return DailyReport(
      date: json['date']?.toString() ?? '',
      orderCount: (json['order_count'] as num?)?.toInt() ?? 0,
      totalSaleCents: (json['total_sale_cents'] as num?)?.toInt() ?? 0,
      itemsSubtotalCents: (json['items_subtotal_cents'] as num?)?.toInt() ?? 0,
      serviceChargeCents: (json['service_charge_cents'] as num?)?.toInt() ?? 0,
      deliveryChargeCents: (json['delivery_charge_cents'] as num?)?.toInt() ?? 0,
      products: (json['products'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => DailyReportProduct.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class HostSettings {
  const HostSettings({
    required this.restaurantName,
    this.contactPhone = '',
    this.address = '',
    required this.customerPrinter,
    required this.kitchenPrinter,
    required this.taxBps,
    required this.currency,
    this.serviceChargeMode = ServiceChargeMode.manual,
    this.serviceChargeBps = 0,
    this.kitchenPrintMode = 'when_no_kds',
    this.kitchenAlertMinutes = 10,
    this.hallDisplayShowMinutes = 10,
    this.hallDisplayMessage = 'Please collect your order when ready',
    this.hasBankQr = false,
    required this.lanIp,
    required this.port,
    this.hostId,
    this.pairing,
    this.lastSnapshotAt,
  });

  final String restaurantName;
  final String contactPhone;
  final String address;
  final String customerPrinter;
  final String kitchenPrinter;
  final int taxBps;
  final String currency;
  final ServiceChargeMode serviceChargeMode;
  final int serviceChargeBps;
  /// always | when_no_kds | never
  final String kitchenPrintMode;
  final int kitchenAlertMinutes;
  final int hallDisplayShowMinutes;
  final String hallDisplayMessage;
  final bool hasBankQr;
  final String lanIp;
  final int port;
  final String? hostId;
  final String? pairing;
  final String? lastSnapshotAt;

  factory HostSettings.fromJson(Map<String, dynamic> json) {
    final network = json['network'] as Map<String, dynamic>? ?? {};
    final backup = json['backup'] as Map<String, dynamic>? ?? {};
    final mode = json['kitchen_print_mode'] as String? ?? 'when_no_kds';
    return HostSettings(
      restaurantName: json['restaurant_name'] as String? ?? 'TillSync',
      contactPhone: json['contact_phone'] as String? ?? '',
      address: json['address'] as String? ?? '',
      customerPrinter: json['customer_printer'] as String? ?? '',
      kitchenPrinter: json['kitchen_printer'] as String? ?? '',
      taxBps: json['tax_bps'] as int? ?? 0,
      currency: json['currency'] as String? ?? 'PKR',
      serviceChargeMode: ServiceChargeMode.fromName(json['service_charge_mode'] as String?),
      serviceChargeBps: (json['service_charge_bps'] as num?)?.toInt() ?? 0,
      kitchenPrintMode: mode == 'always' || mode == 'never' || mode == 'when_no_kds'
          ? mode
          : 'when_no_kds',
      kitchenAlertMinutes: (json['kitchen_alert_minutes'] as num?)?.toInt() ?? 10,
      hallDisplayShowMinutes:
          (json['hall_display_show_minutes'] as num?)?.toInt() ?? 10,
      hallDisplayMessage: json['hall_display_message'] as String? ??
          'Please collect your order when ready',
      hasBankQr: json['has_bank_qr'] as bool? ?? false,
      lanIp: network['lan_ip'] as String? ?? '',
      port: (network['port'] as num?)?.toInt() ?? 3000,
      hostId: (json['host_id'] ?? network['host_id'])?.toString(),
      pairing: network['pairing']?.toString(),
      lastSnapshotAt: backup['last_snapshot_at'] as String?,
    );
  }

  HostSettings copyWith({
    String? restaurantName,
    String? contactPhone,
    String? address,
    String? customerPrinter,
    String? kitchenPrinter,
    int? taxBps,
    String? currency,
    ServiceChargeMode? serviceChargeMode,
    int? serviceChargeBps,
    String? kitchenPrintMode,
    int? kitchenAlertMinutes,
    int? hallDisplayShowMinutes,
    String? hallDisplayMessage,
    bool? hasBankQr,
    String? lanIp,
    int? port,
    String? hostId,
    String? pairing,
    String? lastSnapshotAt,
  }) {
    return HostSettings(
      restaurantName: restaurantName ?? this.restaurantName,
      contactPhone: contactPhone ?? this.contactPhone,
      address: address ?? this.address,
      customerPrinter: customerPrinter ?? this.customerPrinter,
      kitchenPrinter: kitchenPrinter ?? this.kitchenPrinter,
      taxBps: taxBps ?? this.taxBps,
      currency: currency ?? this.currency,
      serviceChargeMode: serviceChargeMode ?? this.serviceChargeMode,
      serviceChargeBps: serviceChargeBps ?? this.serviceChargeBps,
      kitchenPrintMode: kitchenPrintMode ?? this.kitchenPrintMode,
      kitchenAlertMinutes: kitchenAlertMinutes ?? this.kitchenAlertMinutes,
      hallDisplayShowMinutes: hallDisplayShowMinutes ?? this.hallDisplayShowMinutes,
      hallDisplayMessage: hallDisplayMessage ?? this.hallDisplayMessage,
      hasBankQr: hasBankQr ?? this.hasBankQr,
      lanIp: lanIp ?? this.lanIp,
      port: port ?? this.port,
      hostId: hostId ?? this.hostId,
      pairing: pairing ?? this.pairing,
      lastSnapshotAt: lastSnapshotAt ?? this.lastSnapshotAt,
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
  waiter,
  kitchen;

  static UserRole fromName(String name) {
    switch (name) {
      case 'admin':
        return UserRole.admin;
      case 'kitchen':
        return UserRole.kitchen;
      default:
        return UserRole.waiter;
    }
  }
}

enum KitchenStatus {
  queued,
  preparing,
  ready,
  served;

  String get apiName => name;

  static KitchenStatus fromName(String? name) {
    switch (name) {
      case 'preparing':
        return KitchenStatus.preparing;
      case 'ready':
        return KitchenStatus.ready;
      case 'served':
        return KitchenStatus.served;
      default:
        return KitchenStatus.queued;
    }
  }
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
    this.hostId,
    this.allowedModules,
    this.displayToken,
  });

  final String? userId;
  final String? name;
  final UserRole? role;
  final String? hostBaseUrl;
  /// Stable venue identity from the host (`/api/health.host_id`). Survives IP changes.
  final String? hostId;

  /// Null = all licensed modules (role default).
  final List<String>? allowedModules;

  /// Long-lived token for hall display devices (no PIN login).
  final String? displayToken;

  bool get isPaired =>
      (hostBaseUrl != null && hostBaseUrl!.isNotEmpty) ||
      (hostId != null && hostId!.isNotEmpty);
  bool get isLoggedIn => userId != null && role != null;
  bool get isDisplayPaired =>
      displayToken != null && displayToken!.isNotEmpty;

  DeviceSession copyWith({
    String? userId,
    String? name,
    UserRole? role,
    String? hostBaseUrl,
    String? hostId,
    List<String>? allowedModules,
    String? displayToken,
    bool clearUser = false,
    bool clearHost = false,
    bool clearAllowedModules = false,
    bool clearDisplayToken = false,
  }) {
    return DeviceSession(
      userId: clearUser ? null : (userId ?? this.userId),
      name: clearUser ? null : (name ?? this.name),
      role: clearUser ? null : (role ?? this.role),
      hostBaseUrl: clearHost ? null : (hostBaseUrl ?? this.hostBaseUrl),
      hostId: clearHost ? null : (hostId ?? this.hostId),
      allowedModules: clearUser || clearAllowedModules
          ? null
          : (allowedModules ?? this.allowedModules),
      displayToken: clearHost || clearDisplayToken
          ? null
          : (displayToken ?? this.displayToken),
    );
  }
}

class DisplayQueueItem {
  const DisplayQueueItem({
    required this.displayNo,
    required this.orderType,
    this.customerName,
    this.tableNumber,
    this.readyAt,
  });

  final int displayNo;
  final String orderType;
  final String? customerName;
  final String? tableNumber;
  final String? readyAt;

  factory DisplayQueueItem.fromJson(Map<String, dynamic> json) {
    return DisplayQueueItem(
      displayNo: (json['display_no'] as num).toInt(),
      orderType: json['order_type'] as String? ?? 'dine_in',
      customerName: json['customer_name'] as String?,
      tableNumber: json['table_number'] as String?,
      readyAt: json['ready_at'] as String?,
    );
  }
}

class DisplayQueue {
  const DisplayQueue({
    required this.restaurantName,
    required this.message,
    required this.showMinutes,
    this.preparing = const [],
    this.ready = const [],
  });

  final String restaurantName;
  final String message;
  final int showMinutes;
  final List<DisplayQueueItem> preparing;
  final List<DisplayQueueItem> ready;

  factory DisplayQueue.fromJson(Map<String, dynamic> json) {
    List<DisplayQueueItem> parse(String key) {
      final list = json[key] as List<dynamic>? ?? [];
      return list
          .map((e) => DisplayQueueItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    }

    return DisplayQueue(
      restaurantName: json['restaurant_name'] as String? ?? 'TillSync',
      message: json['message'] as String? ?? '',
      showMinutes: (json['show_minutes'] as num?)?.toInt() ?? 10,
      preparing: parse('preparing'),
      ready: parse('ready'),
    );
  }
}

class HostEndpoint {
  const HostEndpoint({required this.host, required this.port, this.hostId});

  final String host;
  final int port;
  final String? hostId;

  String get baseUrl => 'http://$host:$port';
  String get wsUrl => 'ws://$host:$port/ws';
}

enum OrderSource {
  tablet,
  online;

  static OrderSource fromName(String? name) => name == 'online' ? OrderSource.online : OrderSource.tablet;
}

enum OrderType {
  dineIn,
  takeaway,
  delivery;

  String get apiName {
    switch (this) {
      case OrderType.dineIn:
        return 'dine_in';
      case OrderType.takeaway:
        return 'takeaway';
      case OrderType.delivery:
        return 'delivery';
    }
  }

  String get label {
    switch (this) {
      case OrderType.dineIn:
        return 'Dine in';
      case OrderType.takeaway:
        return 'Takeaway';
      case OrderType.delivery:
        return 'Delivery';
    }
  }

  static OrderType fromName(String? name) {
    switch (name) {
      case 'takeaway':
        return OrderType.takeaway;
      case 'delivery':
        return OrderType.delivery;
      default:
        return OrderType.dineIn;
    }
  }
}

enum PaymentStatus {
  unpaid,
  paid;

  String get apiName => this == PaymentStatus.paid ? 'paid' : 'unpaid';

  String get label => this == PaymentStatus.paid ? 'Paid' : 'Unpaid';

  static PaymentStatus fromName(String? name) =>
      name == 'paid' ? PaymentStatus.paid : PaymentStatus.unpaid;
}

class Hall {
  const Hall({
    required this.id,
    required this.name,
    this.sortOrder = 0,
    this.active = true,
    this.createdAt,
  });

  final String id;
  final String name;
  final int sortOrder;
  final bool active;
  final String? createdAt;

  factory Hall.fromJson(Map<String, dynamic> json) {
    return Hall(
      id: json['id'] as String,
      name: json['name'] as String,
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      active: (json['active'] as num?)?.toInt() != 0,
      createdAt: json['created_at'] as String?,
    );
  }
}

class DiningTable {
  const DiningTable({
    required this.id,
    required this.hallId,
    required this.name,
    this.hallName,
    this.sortOrder = 0,
    this.active = true,
    this.occupied = false,
    this.occupiedByOrderId,
    this.createdAt,
  });

  final String id;
  final String hallId;
  final String name;
  final String? hallName;
  final int sortOrder;
  final bool active;
  final bool occupied;
  final String? occupiedByOrderId;
  final String? createdAt;

  String get label {
    final hall = hallName;
    if (hall == null || hall.isEmpty) return name;
    return '$hall · $name';
  }

  factory DiningTable.fromJson(Map<String, dynamic> json) {
    return DiningTable(
      id: json['id'] as String,
      hallId: json['hall_id'] as String,
      name: json['name'] as String,
      hallName: json['hall_name'] as String?,
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      active: (json['active'] as num?)?.toInt() != 0,
      occupied: json['occupied'] as bool? ?? false,
      occupiedByOrderId: json['occupied_by_order_id'] as String?,
      createdAt: json['created_at'] as String?,
    );
  }
}

class FloorPlan {
  const FloorPlan({this.halls = const [], this.tables = const []});

  final List<Hall> halls;
  final List<DiningTable> tables;

  factory FloorPlan.fromJson(Map<String, dynamic> json) {
    final halls = (json['halls'] as List<dynamic>? ?? [])
        .map((e) => Hall.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    final tables = (json['tables'] as List<dynamic>? ?? [])
        .map((e) => DiningTable.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    return FloorPlan(halls: halls, tables: tables);
  }

  List<DiningTable> tablesForHall(String? hallId, {bool activeOnly = true}) {
    return tables.where((t) {
      if (hallId != null && t.hallId != hallId) return false;
      if (activeOnly && !t.active) return false;
      return true;
    }).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }
}

class Employee {
  const Employee({
    required this.id,
    required this.name,
    this.phone,
    this.email,
    this.jobTitle,
    required this.joiningDate,
    required this.active,
    this.notes,
    required this.fingerprintEnrolled,
    this.fingerprintEnrolledAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String? phone;
  final String? email;
  final String? jobTitle;
  final String joiningDate;
  final bool active;
  final String? notes;
  final bool fingerprintEnrolled;
  final String? fingerprintEnrolledAt;
  final String createdAt;
  final String updatedAt;

  factory Employee.fromJson(Map<String, dynamic> json) {
    return Employee(
      id: json['id'] as String,
      name: json['name'] as String,
      phone: json['phone'] as String?,
      email: json['email'] as String?,
      jobTitle: json['job_title'] as String?,
      joiningDate: json['joining_date'] as String? ?? '',
      active: (json['active'] as num?)?.toInt() != 0,
      notes: json['notes'] as String?,
      fingerprintEnrolled: json['fingerprint_enrolled'] as bool? ?? false,
      fingerprintEnrolledAt: json['fingerprint_enrolled_at'] as String?,
      createdAt: json['created_at'] as String? ?? '',
      updatedAt: json['updated_at'] as String? ?? '',
    );
  }
}

class AttendanceDay {
  const AttendanceDay({
    required this.id,
    required this.employeeId,
    required this.dayKey,
    this.checkInAt,
    this.checkOutAt,
    required this.employeeName,
    required this.workedMinutes,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String employeeId;
  final String dayKey;
  final String? checkInAt;
  final String? checkOutAt;
  final String employeeName;
  final int workedMinutes;
  final String? createdAt;
  final String? updatedAt;

  bool get isCheckedIn => checkInAt != null && checkInAt!.isNotEmpty;
  bool get isCheckedOut => checkOutAt != null && checkOutAt!.isNotEmpty;
  bool get isComplete => isCheckedIn && isCheckedOut;

  String get hoursLabel {
    final h = workedMinutes ~/ 60;
    final m = workedMinutes % 60;
    return '${h}h ${m.toString().padLeft(2, '0')}m';
  }

  factory AttendanceDay.fromJson(Map<String, dynamic> json) {
    return AttendanceDay(
      id: json['id'] as String,
      employeeId: json['employee_id'] as String,
      dayKey: json['day_key'] as String,
      checkInAt: json['check_in_at'] as String?,
      checkOutAt: json['check_out_at'] as String?,
      employeeName: json['employee_name'] as String? ?? '',
      workedMinutes: (json['worked_minutes'] as num?)?.toInt() ?? 0,
      createdAt: json['created_at'] as String?,
      updatedAt: json['updated_at'] as String?,
    );
  }
}

class AttendanceSummary {
  const AttendanceSummary({
    required this.totalMinutes,
    required this.daysWorked,
    this.days = const [],
  });

  final int totalMinutes;
  final int daysWorked;
  final List<AttendanceDay> days;

  String get hoursLabel {
    final h = totalMinutes ~/ 60;
    final m = totalMinutes % 60;
    return '${h}h ${m.toString().padLeft(2, '0')}m';
  }

  factory AttendanceSummary.fromJson(Map<String, dynamic> json) {
    final list = json['days'] as List<dynamic>? ?? [];
    return AttendanceSummary(
      totalMinutes: (json['total_minutes'] as num?)?.toInt() ?? 0,
      daysWorked: (json['days_worked'] as num?)?.toInt() ?? 0,
      days: list.map((e) => AttendanceDay.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
    );
  }
}

class SalarySlip {
  const SalarySlip({
    required this.id,
    required this.employeeId,
    required this.employeeName,
    this.employeePhone,
    this.employeeJobTitle,
    required this.fromDate,
    required this.toDate,
    required this.hourlyRateCents,
    required this.totalMinutes,
    required this.daysWorked,
    required this.grossCents,
    required this.generatedAt,
  });

  final String id;
  final String employeeId;
  final String employeeName;
  final String? employeePhone;
  final String? employeeJobTitle;
  final String fromDate;
  final String toDate;
  final int hourlyRateCents;
  final int totalMinutes;
  final int daysWorked;
  final int grossCents;
  final String generatedAt;

  String get hoursLabel {
    final h = totalMinutes ~/ 60;
    final m = totalMinutes % 60;
    return '${h}h ${m.toString().padLeft(2, '0')}m';
  }

  factory SalarySlip.fromJson(Map<String, dynamic> json) {
    return SalarySlip(
      id: json['id'] as String,
      employeeId: json['employee_id'] as String,
      employeeName: json['employee_name'] as String? ?? '',
      employeePhone: json['employee_phone'] as String?,
      employeeJobTitle: json['employee_job_title'] as String?,
      fromDate: json['from_date'] as String,
      toDate: json['to_date'] as String,
      hourlyRateCents: (json['hourly_rate_cents'] as num).toInt(),
      totalMinutes: (json['total_minutes'] as num).toInt(),
      daysWorked: (json['days_worked'] as num?)?.toInt() ?? 0,
      grossCents: (json['gross_cents'] as num).toInt(),
      generatedAt: json['generated_at'] as String? ?? '',
    );
  }
}

enum IngredientUnit { g, ml, pcs }

extension IngredientUnitX on IngredientUnit {
  String get apiName => name;
  String get label => switch (this) {
        IngredientUnit.g => 'g',
        IngredientUnit.ml => 'ml',
        IngredientUnit.pcs => 'pcs',
      };

  static IngredientUnit fromName(String? name) {
    switch (name) {
      case 'ml':
        return IngredientUnit.ml;
      case 'pcs':
        return IngredientUnit.pcs;
      case 'g':
      default:
        return IngredientUnit.g;
    }
  }
}

class Ingredient {
  const Ingredient({
    required this.id,
    required this.name,
    required this.unit,
    required this.stockQty,
    this.lowStockQty = 0,
    this.active = true,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final IngredientUnit unit;
  final double stockQty;
  final double lowStockQty;
  final bool active;
  final String updatedAt;

  bool get isLowStock => lowStockQty > 0 && stockQty <= lowStockQty;

  String formatQty([double? qty]) {
    final v = qty ?? stockQty;
    return formatIngredientQty(v, unit);
  }

  factory Ingredient.fromJson(Map<String, dynamic> json) {
    return Ingredient(
      id: json['id'] as String,
      name: json['name'] as String,
      unit: IngredientUnitX.fromName(json['unit'] as String?),
      stockQty: (json['stock_qty'] as num?)?.toDouble() ?? 0,
      lowStockQty: (json['low_stock_qty'] as num?)?.toDouble() ?? 0,
      active: Product._asBool(json['active']),
      updatedAt: json['updated_at'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'unit': unit.apiName,
        'stock_qty': stockQty,
        'low_stock_qty': lowStockQty,
        'active': active,
        'updated_at': updatedAt,
      };

  Ingredient copyWith({double? stockQty, double? lowStockQty, bool? active, String? updatedAt}) {
    return Ingredient(
      id: id,
      name: name,
      unit: unit,
      stockQty: stockQty ?? this.stockQty,
      lowStockQty: lowStockQty ?? this.lowStockQty,
      active: active ?? this.active,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

String formatIngredientQty(double qty, IngredientUnit unit) {
  if (unit == IngredientUnit.pcs) {
    return qty == qty.roundToDouble() ? '${qty.round()} pcs' : '${qty.toStringAsFixed(1)} pcs';
  }
  if (unit == IngredientUnit.g) {
    if (qty >= 1000) {
      final kg = qty / 1000;
      return kg == kg.roundToDouble() ? '${kg.round()} kg' : '${kg.toStringAsFixed(2)} kg';
    }
    return qty == qty.roundToDouble() ? '${qty.round()} g' : '${qty.toStringAsFixed(0)} g';
  }
  // ml
  if (qty >= 1000) {
    final liters = qty / 1000;
    return liters == liters.roundToDouble() ? '${liters.round()} L' : '${liters.toStringAsFixed(2)} L';
  }
  return qty == qty.roundToDouble() ? '${qty.round()} ml' : '${qty.toStringAsFixed(0)} ml';
}

class RecipeLine {
  const RecipeLine({
    required this.id,
    required this.recipeId,
    required this.ingredientId,
    required this.qty,
    this.ingredientName,
    this.ingredientUnit,
  });

  final String id;
  final String recipeId;
  final String ingredientId;
  final double qty;
  final String? ingredientName;
  final IngredientUnit? ingredientUnit;

  factory RecipeLine.fromJson(Map<String, dynamic> json) {
    return RecipeLine(
      id: json['id'] as String? ?? '',
      recipeId: json['recipe_id'] as String? ?? '',
      ingredientId: json['ingredient_id'] as String,
      qty: (json['qty'] as num).toDouble(),
      ingredientName: json['ingredient_name'] as String?,
      ingredientUnit: json['ingredient_unit'] == null
          ? null
          : IngredientUnitX.fromName(json['ingredient_unit'] as String?),
    );
  }

  Map<String, dynamic> toJson() => {
        'ingredient_id': ingredientId,
        'qty': qty,
      };
}

class Recipe {
  const Recipe({
    required this.id,
    required this.productId,
    this.variantId,
    required this.lines,
    this.updatedAt = '',
  });

  final String id;
  final String productId;
  final String? variantId;
  final List<RecipeLine> lines;
  final String updatedAt;

  factory Recipe.fromJson(Map<String, dynamic> json) {
    final rawLines = json['lines'] as List<dynamic>? ?? [];
    return Recipe(
      id: json['id'] as String? ?? '',
      productId: json['product_id'] as String,
      variantId: json['variant_id'] as String?,
      updatedAt: json['updated_at'] as String? ?? '',
      lines: rawLines.map((e) => RecipeLine.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
    );
  }
}

enum AdminSection {
  booth,
  customers,
  menu,
  products,
  stock,
  orders,
  sales,
  dailyReport,
  analytics,
  expenses,
  users,
  staff,
  tables,
  settings,
}

class ExpenseCategory {
  const ExpenseCategory({
    required this.id,
    required this.name,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final int sortOrder;

  factory ExpenseCategory.fromJson(Map<String, dynamic> json) {
    return ExpenseCategory(
      id: json['id'] as String,
      name: json['name'] as String,
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
    );
  }
}

class Expense {
  const Expense({
    required this.id,
    required this.title,
    this.description,
    required this.categoryId,
    required this.categoryName,
    required this.amountCents,
    this.imageUrl,
    required this.spentAt,
    this.createdByUserId,
    required this.createdAt,
    required this.updatedAt,
    this.deleted = 0,
  });

  final String id;
  final String title;
  final String? description;
  final String categoryId;
  final String categoryName;
  final int amountCents;
  final String? imageUrl;
  final String spentAt;
  final String? createdByUserId;
  final String createdAt;
  final String updatedAt;
  final int deleted;

  factory Expense.fromJson(Map<String, dynamic> json) {
    return Expense(
      id: json['id'] as String,
      title: json['title'] as String? ?? '',
      description: json['description'] as String?,
      categoryId: json['category_id'] as String? ?? '',
      categoryName: json['category_name'] as String? ?? '',
      amountCents: (json['amount_cents'] as num?)?.toInt() ?? 0,
      imageUrl: json['image_url'] as String?,
      spentAt: json['spent_at'] as String? ?? '',
      createdByUserId: json['created_by_user_id'] as String?,
      createdAt: json['created_at'] as String? ?? '',
      updatedAt: json['updated_at'] as String? ?? '',
      deleted: (json['deleted'] as num?)?.toInt() ?? 0,
    );
  }
}

class PnlByCategory {
  const PnlByCategory({
    required this.categoryId,
    required this.name,
    required this.amountCents,
  });

  final String categoryId;
  final String name;
  final int amountCents;

  factory PnlByCategory.fromJson(Map<String, dynamic> json) {
    return PnlByCategory(
      categoryId: json['category_id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      amountCents: (json['amount_cents'] as num?)?.toInt() ?? 0,
    );
  }
}

class PnlSummary {
  const PnlSummary({
    required this.from,
    required this.to,
    required this.salesCents,
    required this.expensesCents,
    required this.netCents,
    required this.byCategory,
    required this.expenses,
  });

  final String from;
  final String to;
  final int salesCents;
  final int expensesCents;
  final int netCents;
  final List<PnlByCategory> byCategory;
  final List<Expense> expenses;

  factory PnlSummary.fromJson(Map<String, dynamic> json) {
    return PnlSummary(
      from: json['from'] as String? ?? '',
      to: json['to'] as String? ?? '',
      salesCents: (json['sales_cents'] as num?)?.toInt() ?? 0,
      expensesCents: (json['expenses_cents'] as num?)?.toInt() ?? 0,
      netCents: (json['net_cents'] as num?)?.toInt() ?? 0,
      byCategory: (json['by_category'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => PnlByCategory.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      expenses: (json['expenses'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => Expense.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

