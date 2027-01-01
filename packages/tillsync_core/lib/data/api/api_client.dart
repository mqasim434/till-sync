import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../domain/license/license_models.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/models.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  bool get isClientError => statusCode != null && statusCode! >= 400 && statusCode! < 500;

  /// Validation / business errors that should not be retried.
  bool get isPermanent =>
      statusCode == 400 ||
      statusCode == 409 ||
      statusCode == 422 ||
      message.toLowerCase().contains('already occupied') ||
      message.toLowerCase().contains('string must contain') ||
      message.toLowerCase().contains('too long') ||
      message.toLowerCase().contains('too_big');

  @override
  String toString() => message;
}

String messageFromDio(DioException e) {
  final data = e.response?.data;
  if (data is Map && data['error'] is String) {
    final err = (data['error'] as String).trim();
    // Fastify unknown-route body: { error: "Not Found", message: "Route … not found" }
    if (err.toLowerCase() == 'not found') {
      return 'Host is outdated or missing this API. Quit TillSync, end Node on port 3000, then restart so server/dist reloads.';
    }
    return err;
  }
  if (e.type == DioExceptionType.receiveTimeout || e.type == DioExceptionType.sendTimeout) {
    return 'Print timed out waiting for the host/printer. Check the Windows default printer is POS-80 (or your thermal) and not stuck, then try again.';
  }
  if (e.response?.statusCode == 409) {
    return 'That name is already in use';
  }
  if (e.response?.statusCode == 404) {
    return 'Not found on host (update server/dist, restart host, or wait for the order to sync)';
  }
  if (e.response?.statusCode != null) return 'Request failed (${e.response!.statusCode})';
  return e.message ?? 'Network error';
}

ApiException apiExceptionFromDio(DioException e) =>
    ApiException(messageFromDio(e), statusCode: e.response?.statusCode);

class ApiClient {
  ApiClient();

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 4),
      receiveTimeout: const Duration(seconds: 8),
      sendTimeout: const Duration(seconds: 8),
      // Do not set Content-Type globally. Empty DELETE/PATCH bodies with
      // application/json make Fastify return 400.
    ),
  );

  /// Printing waits on the Windows spooler (logo/QR/RAW), so allow longer.
  static final _printTimeouts = Options(
    sendTimeout: const Duration(seconds: 30),
    receiveTimeout: const Duration(seconds: 90),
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

  void setDisplayToken(String? token) {
    if (token == null || token.isEmpty) {
      _dio.options.headers.remove('x-display-token');
    } else {
      _dio.options.headers['x-display-token'] = token;
    }
  }

  /// Sent on every REST call once the install has a persistent device id.
  void setDeviceHeaders({required String deviceId, required String app}) {
    _dio.options.headers['x-device-id'] = deviceId;
    _dio.options.headers['x-app'] = app;
  }

  String? get deviceIdHeader => _dio.options.headers['x-device-id'] as String?;
  String? get appHeader => _dio.options.headers['x-app'] as String?;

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

  Future<({String userId, String name, UserRole role, List<String>? allowedModules})> login({
    required String name,
    required String pin,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/auth/login',
      data: {'name': name, 'pin': pin},
    );
    final data = res.data ?? {};
    List<String>? allowed;
    final raw = data['allowed_modules'];
    if (raw is List) {
      allowed = raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    }
    return (
      userId: data['user_id'] as String,
      name: data['name'] as String,
      role: UserRole.fromName(data['role'] as String? ?? 'waiter'),
      allowedModules: allowed,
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

  Future<List<Ingredient>> fetchIngredients({bool includeInactive = false}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/ingredients',
      queryParameters: includeInactive ? {'all': '1'} : null,
    );
    final list = res.data?['ingredients'] as List<dynamic>? ?? [];
    return list.map((e) => Ingredient.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Ingredient> upsertIngredient(Map<String, dynamic> body) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>('/api/ingredients', data: body);
      return Ingredient.fromJson(res.data?['ingredient'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<Ingredient> receiveIngredient(String id, {required double delta, String? note}) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/ingredients/$id/receive',
        data: {'delta': delta, if (note != null) 'note': note},
      );
      return Ingredient.fromJson(res.data?['ingredient'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<Ingredient> setIngredientQty(String id, {required double stockQty, String? note}) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/ingredients/$id/set-qty',
        data: {'stock_qty': stockQty, if (note != null) 'note': note},
      );
      return Ingredient.fromJson(res.data?['ingredient'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<Product> receiveProductStock(String id, {required int delta, String? note}) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/products/$id/receive',
        data: {'delta': delta, if (note != null) 'note': note},
      );
      return Product.fromJson(res.data?['product'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<Product> setProductStockQty(String id, {required int stockQty, String? note}) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/products/$id/set-qty',
        data: {'stock_qty': stockQty, if (note != null) 'note': note},
      );
      return Product.fromJson(res.data?['product'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<List<Recipe>> fetchAllRecipes() async {
    final res = await _dio.get<Map<String, dynamic>>('/api/recipes');
    final list = res.data?['recipes'] as List<dynamic>? ?? [];
    return list.map((e) => Recipe.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<Recipe>> fetchProductRecipes(String productId) async {
    final res = await _dio.get<Map<String, dynamic>>('/api/products/$productId/recipes');
    final list = res.data?['recipes'] as List<dynamic>? ?? [];
    return list.map((e) => Recipe.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<Recipe>> saveProductRecipes(
    String productId,
    List<Map<String, dynamic>> recipeDefs,
  ) async {
    try {
      final res = await _dio.put<Map<String, dynamic>>(
        '/api/products/$productId/recipes',
        data: {'recipes': recipeDefs},
      );
      final list = res.data?['recipes'] as List<dynamic>? ?? [];
      return list.map((e) => Recipe.fromJson(e as Map<String, dynamic>)).toList();
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<FloorPlan> fetchFloor() async {
    final res = await _dio.get<Map<String, dynamic>>('/api/floor');
    return FloorPlan.fromJson(res.data ?? {});
  }

  Future<FloorPlan> createHall(String name) async {
    final res = await _dio.post<Map<String, dynamic>>('/api/halls', data: {'name': name});
    return FloorPlan.fromJson(res.data?['floor'] as Map<String, dynamic>? ?? {});
  }

  Future<FloorPlan> patchHall(String id, Map<String, dynamic> body) async {
    final res = await _dio.patch<Map<String, dynamic>>('/api/halls/$id', data: body);
    return FloorPlan.fromJson(res.data?['floor'] as Map<String, dynamic>? ?? {});
  }

  Future<FloorPlan> deleteHall(String id) async {
    final res = await _dio.delete<Map<String, dynamic>>(
      '/api/halls/$id',
      data: const <String, dynamic>{},
    );
    return FloorPlan.fromJson(res.data?['floor'] as Map<String, dynamic>? ?? {});
  }

  Future<FloorPlan> createTable({required String hallId, required String name}) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/tables',
      data: {'hall_id': hallId, 'name': name},
    );
    return FloorPlan.fromJson(res.data?['floor'] as Map<String, dynamic>? ?? {});
  }

  Future<FloorPlan> patchTable(String id, Map<String, dynamic> body) async {
    final res = await _dio.patch<Map<String, dynamic>>('/api/tables/$id', data: body);
    return FloorPlan.fromJson(res.data?['floor'] as Map<String, dynamic>? ?? {});
  }

  Future<FloorPlan> deleteTable(String id) async {
    final res = await _dio.delete<Map<String, dynamic>>(
      '/api/tables/$id',
      data: const <String, dynamic>{},
    );
    return FloorPlan.fromJson(res.data?['floor'] as Map<String, dynamic>? ?? {});
  }

  Future<FloorPlan> releaseTable(String id) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/tables/$id/release',
        data: const <String, dynamic>{},
      );
      return FloorPlan.fromJson(res.data?['floor'] as Map<String, dynamic>? ?? {});
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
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

  Future<List<Order>> fetchKitchenTickets({String? station}) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/api/kitchen/tickets',
        queryParameters: {
          if (station != null && station.isNotEmpty) 'station': station,
        },
      );
      final list = res.data?['tickets'] as List<dynamic>? ?? [];
      final out = <Order>[];
      for (final e in list) {
        if (e is! Map) continue;
        try {
          out.add(Order.fromJson(Map<String, dynamic>.from(e)));
        } catch (_) {}
      }
      return out;
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<List<String>> fetchKitchenStations() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/api/kitchen/stations');
      final list = res.data?['stations'] as List<dynamic>? ?? [];
      return list.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<Order> patchKitchenTicket(String orderId, KitchenStatus status) async {
    try {
      final res = await _dio.patch<Map<String, dynamic>>(
        '/api/kitchen/tickets/$orderId',
        data: {'status': status.apiName},
      );
      final ticket = res.data?['ticket'];
      if (ticket is! Map) throw ApiException('Invalid kitchen ticket response');
      return Order.fromJson(Map<String, dynamic>.from(ticket));
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<List<Order>> fetchOrders({String? date, String? from, String? to}) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/api/orders',
        queryParameters: {
          if (date != null) 'date': date,
          if (from != null) 'from': from,
          if (to != null) 'to': to,
        },
      );
      final list = res.data?['orders'] as List<dynamic>? ?? [];
      final out = <Order>[];
      for (final e in list) {
        if (e is! Map) continue;
        try {
          out.add(Order.fromJson(Map<String, dynamic>.from(e)));
        } catch (_) {
          // Skip corrupt rows so one bad order cannot break booth/sales sync.
        }
      }
      return out;
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<Order> cancelOrder(String orderId) async {
    try {
      // Fastify rejects empty bodies when Content-Type is application/json.
      final res = await _dio.patch<Map<String, dynamic>>(
        '/api/orders/$orderId/cancel',
        data: const <String, dynamic>{},
      );
      final orderJson = res.data?['order'];
      if (orderJson is! Map) throw ApiException('Invalid response from host');
      return Order.fromJson(Map<String, dynamic>.from(orderJson));
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<Order> updateOrder({
    required String orderId,
    required Map<String, dynamic> body,
  }) async {
    try {
      final res = await _dio.put<Map<String, dynamic>>(
        '/api/orders/$orderId',
        data: body,
        options: _printTimeouts,
      );
      final orderJson = res.data?['order'];
      if (orderJson is! Map) throw ApiException('Invalid response from host');
      return Order.fromJson(Map<String, dynamic>.from(orderJson));
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  /// Returns the updated order. [printed] is false when charge saved but printer failed.
  Future<({Order order, bool printed, String? printError})> applyOrderServiceCharge({
    required String orderId,
    required int serviceChargeCents,
  }) async {
    try {
      final res = await _dio.patch<Map<String, dynamic>>(
        '/api/orders/$orderId/service-charge',
        data: {'service_charge_cents': serviceChargeCents},
        options: _printTimeouts,
      );
      final orderJson = res.data?['order'];
      if (orderJson is! Map) {
        throw ApiException('Invalid response from host');
      }
      final order = Order.fromJson(Map<String, dynamic>.from(orderJson));
      final printed = res.data?['printed'] == true;
      final printError = res.data?['print_error']?.toString();
      return (order: order, printed: printed, printError: printError);
    } on DioException catch (e) {
      throw apiExceptionFromDio(e);
    }
  }

  Future<Order> markOrderPaid(String orderId) async {
    try {
      final res = await _dio.patch<Map<String, dynamic>>(
        '/api/orders/$orderId/mark-paid',
        data: const <String, dynamic>{},
      );
      final orderJson = res.data?['order'];
      if (orderJson is! Map) {
        throw ApiException('Invalid response from host');
      }
      return Order.fromJson(Map<String, dynamic>.from(orderJson));
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<Order?> syncOrder(Map<String, dynamic> payload) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>('/api/sync/orders', data: payload);
      final orderJson = res.data?['order'];
      if (orderJson is Map) return Order.fromJson(Map<String, dynamic>.from(orderJson));
      return null;
    } on DioException catch (e) {
      throw apiExceptionFromDio(e);
    }
  }

  Future<List<StaffUser>> fetchUsers() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/api/users');
      final list = res.data?['users'] as List<dynamic>? ?? [];
      return list.map((e) => StaffUser.fromJson(e as Map<String, dynamic>)).toList();
    } on DioException catch (e) {
      throw apiExceptionFromDio(e);
    }
  }

  Future<StaffUser> createWaiter({required String name, required String pin}) async {
    return createUser(name: name, pin: pin, role: UserRole.waiter);
  }

  Future<StaffUser> createUser({
    required String name,
    required String pin,
    required UserRole role,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/users',
        data: {'name': name, 'pin': pin, 'role': role.name},
      );
      return StaffUser.fromJson(res.data?['user'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw apiExceptionFromDio(e);
    }
  }

  Future<StaffUser> patchUser(String id, Map<String, dynamic> body) async {
    try {
      final res = await _dio.patch<Map<String, dynamic>>('/api/users/$id', data: body);
      return StaffUser.fromJson(res.data?['user'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw apiExceptionFromDio(e);
    }
  }

  Future<AnalyticsSummary> fetchAnalytics({required String from, required String to}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/analytics/summary',
      queryParameters: {'from': from, 'to': to},
    );
    return AnalyticsSummary.fromJson(res.data ?? {});
  }

  Future<DailyReport> fetchDailyReport({required String date}) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/api/analytics/daily-report',
        queryParameters: {'date': date},
      );
      return DailyReport.fromJson(res.data ?? {});
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<HostSettings> fetchSettings() async {
    final res = await _dio.get<Map<String, dynamic>>('/api/settings');
    return HostSettings.fromJson(res.data ?? {});
  }

  Future<LicenseInfo> fetchLicense() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/api/license');
      return LicenseInfo.fromJson(res.data ?? {});
    } on DioException catch (e) {
      throw apiExceptionFromDio(e);
    }
  }

  Future<List<ModuleInfo>> fetchModules() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/api/modules');
      final list = res.data?['modules'] as List<dynamic>? ?? [];
      return list.map((e) => ModuleInfo.fromJson(e as Map<String, dynamic>)).toList();
    } on DioException catch (e) {
      throw apiExceptionFromDio(e);
    }
  }

  Future<({LicenseInfo license, bool restartRequired})> uploadLicense(
    Map<String, dynamic> licenseJson,
  ) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/license',
        data: licenseJson,
      );
      final data = res.data ?? {};
      final summary = data['license'];
      return (
        license: summary is Map<String, dynamic>
            ? LicenseInfo.fromJson(summary)
            : LicenseInfo.fromJson(data),
        restartRequired: data['restart_required'] == true,
      );
    } on DioException catch (e) {
      throw apiExceptionFromDio(e);
    }
  }

  Future<List<Map<String, dynamic>>> fetchDevices() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/api/devices');
      final list = res.data?['devices'] as List<dynamic>? ?? [];
      return list.cast<Map<String, dynamic>>();
    } on DioException catch (e) {
      throw apiExceptionFromDio(e);
    }
  }

  Future<void> revokeDevice(String deviceId) async {
    try {
      await _dio.post<Map<String, dynamic>>('/api/devices/$deviceId/revoke');
    } on DioException catch (e) {
      throw apiExceptionFromDio(e);
    }
  }

  Future<({String code, String expiresAt, String qrPayload})> createDisplayPairingCode() async {
    try {
      final res = await _dio.post<Map<String, dynamic>>('/api/display/pairing-codes');
      final data = res.data ?? {};
      return (
        code: data['code'] as String? ?? '',
        expiresAt: data['expires_at'] as String? ?? '',
        qrPayload: data['qr_payload'] as String? ?? data['code'] as String? ?? '',
      );
    } on DioException catch (e) {
      throw apiExceptionFromDio(e);
    }
  }

  Future<String> pairHallDisplay({
    required String code,
    required String deviceId,
    String? name,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/display/pair',
        data: {
          'code': code,
          'device_id': deviceId,
          if (name != null) 'name': name,
        },
      );
      final token = res.data?['token'] as String?;
      if (token == null || token.isEmpty) {
        throw ApiException('Display pairing failed');
      }
      return token;
    } on DioException catch (e) {
      throw apiExceptionFromDio(e);
    }
  }

  Future<DisplayQueue> fetchDisplayQueue() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/api/display/queue');
      return DisplayQueue.fromJson(res.data ?? {});
    } on DioException catch (e) {
      throw apiExceptionFromDio(e);
    }
  }

  Future<HostSettings> saveSettings(Map<String, dynamic> body) async {
    final res = await _dio.patch<Map<String, dynamic>>('/api/settings', data: body);
    return HostSettings.fromJson(res.data ?? {});
  }

  Future<Uint8List?> fetchBankQrImage() async {
    try {
      final res = await _dio.get<List<int>>(
        '/api/settings/bank-qr',
        options: Options(responseType: ResponseType.bytes),
      );
      final data = res.data;
      if (data == null || data.isEmpty) return null;
      return Uint8List.fromList(data);
    } catch (_) {
      return null;
    }
  }

  Future<HostSettings> uploadBankQr({
    required Uint8List bytes,
    required String mime,
  }) async {
    final b64 = base64Encode(bytes);
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/settings/bank-qr',
      data: {
        'image_base64': 'data:$mime;base64,$b64',
        'mime': mime,
      },
    );
    return HostSettings.fromJson(res.data ?? {});
  }

  Future<HostSettings> deleteBankQr() async {
    final res = await _dio.delete<Map<String, dynamic>>(
      '/api/settings/bank-qr',
      data: const <String, dynamic>{},
    );
    return HostSettings.fromJson(res.data ?? {});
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

  Future<Map<String, dynamic>> testPrint() async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/settings/test-print',
        options: _printTimeouts,
      );
      return res.data ?? {};
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<Map<String, dynamic>> fetchPrinters() async {
    final res = await _dio.get<Map<String, dynamic>>('/api/settings/printers');
    return res.data ?? {};
  }

  Future<List<Employee>> fetchEmployees({bool activeOnly = false}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/employees',
      queryParameters: {if (activeOnly) 'active_only': '1'},
    );
    final list = res.data?['employees'] as List<dynamic>? ?? [];
    return list.map((e) => Employee.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<Employee> createEmployee(Map<String, dynamic> body) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>('/api/employees', data: body);
      return Employee.fromJson(Map<String, dynamic>.from(res.data?['employee'] as Map));
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<Employee> patchEmployee(String id, Map<String, dynamic> body) async {
    try {
      final res = await _dio.patch<Map<String, dynamic>>('/api/employees/$id', data: body);
      return Employee.fromJson(Map<String, dynamic>.from(res.data?['employee'] as Map));
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<Employee> enrollFingerprint(String employeeId, String template) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/employees/$employeeId/fingerprint',
        data: {'template': template},
      );
      return Employee.fromJson(Map<String, dynamic>.from(res.data?['employee'] as Map));
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<Employee> clearFingerprint(String employeeId) async {
    try {
      final res = await _dio.delete<Map<String, dynamic>>(
        '/api/employees/$employeeId/fingerprint',
        data: const <String, dynamic>{},
      );
      return Employee.fromJson(Map<String, dynamic>.from(res.data?['employee'] as Map));
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<List<AttendanceDay>> fetchAttendance({
    required String from,
    required String to,
    String? employeeId,
  }) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/attendance',
      queryParameters: {
        'from': from,
        'to': to,
        if (employeeId != null) 'employee_id': employeeId,
      },
    );
    final list = res.data?['attendance'] as List<dynamic>? ?? [];
    return list.map((e) => AttendanceDay.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<AttendanceSummary> fetchAttendanceSummary({
    required String employeeId,
    required String from,
    required String to,
  }) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/attendance/summary/$employeeId',
      queryParameters: {'from': from, 'to': to},
    );
    return AttendanceSummary.fromJson(res.data ?? {});
  }

  Future<AttendanceDay> punchAttendance({String? template, String? employeeId}) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/attendance/punch',
        data: {
          if (template != null) 'template': template,
          if (employeeId != null) 'employee_id': employeeId,
        },
      );
      return AttendanceDay.fromJson(Map<String, dynamic>.from(res.data?['attendance'] as Map));
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<List<SalarySlip>> fetchSalarySlips({String? employeeId}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/salary-slips',
      queryParameters: {if (employeeId != null) 'employee_id': employeeId},
    );
    final list = res.data?['slips'] as List<dynamic>? ?? [];
    return list.map((e) => SalarySlip.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<SalarySlip> generateSalarySlip({
    required String employeeId,
    required String fromDate,
    required String toDate,
    required int hourlyRateCents,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/salary-slips',
        data: {
          'employee_id': employeeId,
          'from_date': fromDate,
          'to_date': toDate,
          'hourly_rate_cents': hourlyRateCents,
        },
      );
      return SalarySlip.fromJson(Map<String, dynamic>.from(res.data?['slip'] as Map));
    } on DioException catch (e) {
      throw ApiException(messageFromDio(e));
    }
  }

  Future<List<Customer>> fetchCustomers({String? query}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/customers',
      queryParameters: {if (query != null && query.isNotEmpty) 'q': query},
    );
    final list = res.data?['customers'] as List<dynamic>? ?? [];
    return list
        .whereType<Map>()
        .map((e) => Customer.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<Customer?> lookupCustomer(String phone) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/customers/lookup',
      queryParameters: {'phone': phone},
    );
    final found = res.data?['customer'] as Map?;
    return found == null ? null : Customer.fromJson(Map<String, dynamic>.from(found));
  }

  /// Without [id] an already saved number is updated instead of duplicated.
  Future<Customer> saveCustomer({
    String? id,
    required String name,
    required String phone,
    String? notes,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/customers',
        data: {
          if (id != null) 'id': id,
          'name': name,
          'phone': phone,
          if (notes != null) 'notes': notes,
        },
      );
      return Customer.fromJson(Map<String, dynamic>.from(res.data?['customer'] as Map));
    } on DioException catch (e) {
      throw apiExceptionFromDio(e);
    }
  }

  Future<void> deleteCustomer(String id) async {
    await _dio.delete<Map<String, dynamic>>('/api/customers/$id');
  }

  Future<List<CallLogEntry>> fetchCalls() async {
    final res = await _dio.get<Map<String, dynamic>>('/api/calls');
    final list = res.data?['calls'] as List<dynamic>? ?? [];
    return list
        .whereType<Map>()
        .map((e) => CallLogEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> logCall(CallLogEntry call) async {
    await _dio.post<Map<String, dynamic>>('/api/calls', data: call.toJson());
  }

  Future<List<ExpenseCategory>> fetchExpenseCategories() async {
    final res = await _dio.get<Map<String, dynamic>>('/api/expense-categories');
    final list = res.data?['categories'] as List<dynamic>? ?? [];
    return list
        .whereType<Map>()
        .map((e) => ExpenseCategory.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<ExpenseCategory> createExpenseCategory(String name) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/expense-categories',
      data: {'name': name},
    );
    return ExpenseCategory.fromJson(Map<String, dynamic>.from(res.data?['category'] as Map));
  }

  Future<ExpenseCategory> renameExpenseCategory(String id, String name) async {
    final res = await _dio.patch<Map<String, dynamic>>(
      '/api/expense-categories/$id',
      data: {'name': name},
    );
    return ExpenseCategory.fromJson(Map<String, dynamic>.from(res.data?['category'] as Map));
  }

  Future<void> deleteExpenseCategory(String id) async {
    await _dio.delete<Map<String, dynamic>>('/api/expense-categories/$id');
  }

  Future<List<Expense>> fetchExpenses({String? from, String? to}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/expenses',
      queryParameters: {
        if (from != null) 'from': from,
        if (to != null) 'to': to,
      },
    );
    final list = res.data?['expenses'] as List<dynamic>? ?? [];
    return list
        .whereType<Map>()
        .map((e) => Expense.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<Expense> upsertExpense(Map<String, dynamic> body) async {
    final res = await _dio.post<Map<String, dynamic>>('/api/expenses', data: body);
    return Expense.fromJson(Map<String, dynamic>.from(res.data?['expense'] as Map));
  }

  Future<void> deleteExpense(String id) async {
    await _dio.delete<Map<String, dynamic>>('/api/expenses/$id');
  }

  Future<PnlSummary> fetchPnl({required String from, required String to}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/analytics/pnl',
      queryParameters: {'from': from, 'to': to},
    );
    return PnlSummary.fromJson(res.data ?? {});
  }
}
