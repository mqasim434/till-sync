import 'package:dio/dio.dart';

import '../../domain/models/models.dart';

class ApiException implements Exception {
  ApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

String messageFromDio(DioException e) {
  final data = e.response?.data;
  if (data is Map && data['error'] is String) return data['error'] as String;
  if (e.response?.statusCode == 409) return 'That SKU is already in use';
  if (e.response?.statusCode != null) return 'Request failed (${e.response!.statusCode})';
  return e.message ?? 'Network error';
}

class ApiClient {
  ApiClient();

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 4),
      receiveTimeout: const Duration(seconds: 8),
      sendTimeout: const Duration(seconds: 8),
      headers: {'Content-Type': 'application/json'},
    ),
  );

  void setBaseUrl(String baseUrl) {
    _dio.options.baseUrl = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
  }

  void setAuth({required String userId, required String role}) {
    _dio.options.headers['x-user-id'] = userId;
    _dio.options.headers['x-user-role'] = role;
  }

  void clearAuth() {
    _dio.options.headers.remove('x-user-id');
    _dio.options.headers.remove('x-user-role');
  }

  Future<bool> healthAt(String baseUrl) async {
    setBaseUrl(baseUrl);
    return health();
  }

  Future<bool> health() async {
    try {
      final res = await _dio.get<dynamic>('/api/health');
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<({String userId, String name, UserRole role})> login({
    required String name,
    required String pin,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/auth/login',
      data: {'name': name, 'pin': pin},
    );
    final data = res.data ?? {};
    return (
      userId: data['user_id'] as String,
      name: data['name'] as String,
      role: UserRole.fromName(data['role'] as String? ?? 'waiter'),
    );
  }

  Future<List<StaffUser>> fetchLoginCache() async {
    final res = await _dio.get<Map<String, dynamic>>('/api/auth/cache');
    final list = res.data?['users'] as List<dynamic>? ?? [];
    return list.map((e) => StaffUser.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<Product>> fetchProducts() async {
    final res = await _dio.get<Map<String, dynamic>>('/api/products');
    final list = res.data?['products'] as List<dynamic>? ?? [];
    return list.map((e) => Product.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Product> upsertProduct(Map<String, dynamic> body) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>('/api/products', data: body);
      return Product.fromJson(res.data?['product'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<List<MenuCategory>> fetchCategories() async {
    final res = await _dio.get<Map<String, dynamic>>('/api/categories');
    final list = res.data?['categories'] as List<dynamic>? ?? [];
    return list.map((e) => MenuCategory.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<MenuCategory> createCategory(String name) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>('/api/categories', data: {'name': name});
      return MenuCategory.fromJson(res.data?['category'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<MenuCategory> renameCategory(String id, String name) async {
    try {
      final res = await _dio.patch<Map<String, dynamic>>('/api/categories/$id', data: {'name': name});
      return MenuCategory.fromJson(res.data?['category'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<void> deleteCategory(String id) async {
    try {
      await _dio.delete<Map<String, dynamic>>('/api/categories/$id', data: <String, dynamic>{});
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<void> deleteProduct(String id) async {
    try {
      await _dio.delete<Map<String, dynamic>>('/api/products/$id', data: <String, dynamic>{});
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<List<Order>> fetchOrders({String? date, String? from, String? to}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/orders',
      queryParameters: {
        if (date != null) 'date': date,
        if (from != null) 'from': from,
        if (to != null) 'to': to,
      },
    );
    final list = res.data?['orders'] as List<dynamic>? ?? [];
    return list.map((e) => Order.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Order> cancelOrder(String orderId) async {
    final res = await _dio.patch<Map<String, dynamic>>('/api/orders/$orderId/cancel');
    return Order.fromJson(res.data?['order'] as Map<String, dynamic>);
  }

  Future<Order?> syncOrder(Map<String, dynamic> payload) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>('/api/sync/orders', data: payload);
      final orderJson = res.data?['order'];
      if (orderJson is Map) return Order.fromJson(Map<String, dynamic>.from(orderJson));
      return null;
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<List<StaffUser>> fetchUsers() async {
    final res = await _dio.get<Map<String, dynamic>>('/api/users');
    final list = res.data?['users'] as List<dynamic>? ?? [];
    return list.map((e) => StaffUser.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<StaffUser> createWaiter({required String name, required String pin}) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/users',
      data: {'name': name, 'pin': pin, 'role': 'waiter'},
    );
    return StaffUser.fromJson(res.data?['user'] as Map<String, dynamic>);
  }

  Future<StaffUser> patchUser(String id, Map<String, dynamic> body) async {
    final res = await _dio.patch<Map<String, dynamic>>('/api/users/$id', data: body);
    return StaffUser.fromJson(res.data?['user'] as Map<String, dynamic>);
  }

  Future<AnalyticsSummary> fetchAnalytics({required String from, required String to}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/analytics/summary',
      queryParameters: {'from': from, 'to': to},
    );
    return AnalyticsSummary.fromJson(res.data ?? {});
  }

  Future<HostSettings> fetchSettings() async {
    final res = await _dio.get<Map<String, dynamic>>('/api/settings');
    return HostSettings.fromJson(res.data ?? {});
  }

  Future<void> saveSettings(Map<String, dynamic> body) async {
    await _dio.patch<Map<String, dynamic>>('/api/settings', data: body);
  }

  Future<HostSettings> backupNow() async {
    final res = await _dio.post<Map<String, dynamic>>('/api/settings/backup-now');
    final data = res.data ?? {};
    return HostSettings.fromJson({
      'restaurant_name': '',
      'customer_printer': '',
      'kitchen_printer': '',
      'tax_bps': 0,
      'service_charge_mode': 'manual',
      'service_charge_bps': 0,
      'backup': data['backup'],
      'network': {'lan_ip': '', 'port': 3000},
    });
  }

  Future<void> testPrint() async {
    await _dio.post<Map<String, dynamic>>('/api/settings/test-print');
  }
}
