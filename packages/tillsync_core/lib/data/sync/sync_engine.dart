import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../domain/models/models.dart';
import '../../domain/outbox_policy.dart';
import '../api/api_client.dart';
import '../local_db/local_db.dart';

typedef StatusListener = void Function(SyncSnapshot snapshot);
typedef FloorListener = void Function(FloorPlan floor);
typedef OrderCreatedListener = void Function(Order order);
typedef RediscoverCallback = Future<HostEndpoint?> Function();
typedef HostResolvedCallback = Future<void> Function(HostEndpoint endpoint);
typedef OnlineCallback = Future<void> Function();

class SyncEngine {
  SyncEngine({
    required this.db,
    required this.api,
    required this.onStatus,
    this.onFloor,
    this.onOrderCreated,
    this.onRediscover,
    this.onHostResolved,
    this.onOnline,
  });

  final LocalDb db;
  final ApiClient api;
  final StatusListener onStatus;
  final FloorListener? onFloor;
  final OrderCreatedListener? onOrderCreated;
  final RediscoverCallback? onRediscover;
  final HostResolvedCallback? onHostResolved;
  final OnlineCallback? onOnline;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _wsSub;
  Timer? _heartbeat;
  Timer? _outboxTimer;
  Timer? _reconnectTimer;
  Timer? _healthTimer;
  Timer? _offlineGrace;
  bool _stopped = false;
  bool _wsOpen = false;
  bool _connecting = false;
  bool _hostReachable = false;
  bool _flushing = false;
  bool _rediscovering = false;
  int _backoffSeconds = 1;
  int _failStreak = 0;
  String? _userId;
  String? _role;
  String? _baseUrl;
  String? _wsUrl;
  LinkState _link = LinkState.connecting;
  final _inFlight = <String>{};

  Future<void> start({required String userId, required String role, required String baseUrl}) async {
    _stopped = false;
    _userId = userId;
    _role = role;
    _applyBaseUrl(baseUrl);
    api.setAuth(userId: userId, role: role);
    _outboxTimer?.cancel();
    _outboxTimer = Timer.periodic(const Duration(seconds: 3), (_) => unawaited(_flushOutbox()));
    _healthTimer?.cancel();
    _healthTimer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_pollHealth()));
    _setLink(LinkState.connecting);
    await db.retryFailed();
    await _pollHealth();
    await _connect();
    unawaited(_catchUp());
    unawaited(_flushOutbox());
  }

  Future<void> stop() async {
    _stopped = true;
    _wsOpen = false;
    _connecting = false;
    _reconnectTimer?.cancel();
    _heartbeat?.cancel();
    _outboxTimer?.cancel();
    _healthTimer?.cancel();
    _offlineGrace?.cancel();
    await _wsSub?.cancel();
    await _channel?.sink.close();
  }

  Future<void> retryFailed() => db.retryFailed();

  void _applyBaseUrl(String baseUrl) {
    _baseUrl = baseUrl;
    api.setBaseUrl(baseUrl);
    final uri = Uri.parse(baseUrl);
    final port = uri.hasPort ? uri.port : 3000;
    final deviceId = api.deviceIdHeader;
    final app = api.appHeader;
    final params = <String, String>{
      if (_userId != null) 'user_id': _userId!,
      if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
      if (app != null && app.isNotEmpty) 'app': app,
    };
    final query = params.entries
        .map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    _wsUrl = 'ws://${uri.host}:$port/ws${query.isEmpty ? '' : '?$query'}';
  }

  Future<void> _pollHealth() async {
    if (_stopped) return;
    final ok = await api.health();
    if (ok) {
      _hostReachable = true;
      _failStreak = 0;
      _offlineGrace?.cancel();
      if (_link != LinkState.online) _setLink(LinkState.online);
      if (!_wsOpen && !_stopped) unawaited(_connect());
      return;
    }

    _hostReachable = false;
    _failStreak++;
    if (!_wsOpen) {
      _scheduleOffline();
    }

    // After a couple of failures, try rediscovery (IP may have changed).
    if (_failStreak >= 2) {
      await _tryRediscover();
    }
  }

  void _scheduleOffline() {
    if (_link == LinkState.offline) return;
    if (_link != LinkState.connecting) _setLink(LinkState.connecting);
    _offlineGrace?.cancel();
    _offlineGrace = Timer(const Duration(seconds: 4), () {
      if (_stopped || _hostReachable || _wsOpen) return;
      _setLink(LinkState.offline);
    });
  }

  Future<void> _tryRediscover() async {
    if (_stopped || _rediscovering || onRediscover == null) return;
    _rediscovering = true;
    try {
      final found = await onRediscover!();
      if (found == null || _stopped) return;
      final same = found.baseUrl == _baseUrl;
      if (!same) {
        _applyBaseUrl(found.baseUrl);
        _backoffSeconds = 1;
        _failStreak = 0;
        await onHostResolved?.call(found);
        // Force WS reconnect on the new IP.
        try {
          await _wsSub?.cancel();
          await _channel?.sink.close();
        } catch (_) {}
        _wsOpen = false;
        unawaited(_connect());
        unawaited(_catchUp());
        unawaited(_flushOutbox());
      } else if (found.hostId != null) {
        await onHostResolved?.call(found);
      }
    } catch (_) {
      // keep retrying via timers
    } finally {
      _rediscovering = false;
    }
  }

  Future<void> _connect() async {
    if (_stopped || _wsUrl == null || _wsOpen || _connecting) return;
    _connecting = true;
    try {
      final channel = IOWebSocketChannel.connect(
        Uri.parse(_wsUrl!),
        pingInterval: const Duration(seconds: 10),
      );
      _channel = channel;
      await channel.ready.timeout(const Duration(seconds: 5));
      _wsOpen = true;
      _hostReachable = true;
      _failStreak = 0;
      _backoffSeconds = 1;
      _offlineGrace?.cancel();
      _setLink(LinkState.online);
      _heartbeat?.cancel();
      _heartbeat = Timer.periodic(const Duration(seconds: 10), (_) {
        _send({'type': 'heartbeat.ping', 'user_id': _userId});
      });
      final deviceId = api.deviceIdHeader;
      final app = api.appHeader;
      if (deviceId != null && app != null) {
        _send({'type': 'device.hello', 'device_id': deviceId, 'app': app, 'user_id': _userId});
      }
      _send({'type': 'heartbeat.ping', 'user_id': _userId});
      await _wsSub?.cancel();
      _wsSub = channel.stream.listen(
        _onMessage,
        onDone: _onDisconnected,
        onError: (_) => _onDisconnected(),
      );
      unawaited(_catchUp());
      unawaited(_flushOutbox());
      unawaited(onOnline?.call());
    } catch (_) {
      _onDisconnected();
    } finally {
      _connecting = false;
    }
  }

  void _onDisconnected() {
    _wsOpen = false;
    _heartbeat?.cancel();
    if (_stopped) return;
    _scheduleOffline();
    _failStreak++;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: _backoffSeconds), () async {
      if (_stopped) return;
      // Every other reconnect attempt, rediscover in case the IP changed.
      if (_failStreak >= 2) {
        await _tryRediscover();
      }
      await _connect();
    });
    _backoffSeconds = min(_backoffSeconds * 2, 30);
  }

  void _onMessage(dynamic raw) {
    final text = raw is String
        ? raw
        : raw is List<int>
            ? utf8.decode(raw)
            : raw.toString();
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) return;
    final type = decoded['type'] as String?;
    switch (type) {
      case 'heartbeat.pong':
        _hostReachable = true;
        _failStreak = 0;
        _offlineGrace?.cancel();
        _setLink(LinkState.online);
      case 'sync.ack':
        unawaited(_handleAck(decoded));
      case 'catalog.updated':
        final productJson = decoded['product'];
        if (productJson is Map<String, dynamic>) {
          unawaited(db.upsertProduct(Product.fromJson(productJson)));
        }
      case 'catalog.deleted':
        final deletedId = decoded['product_id'] as String?;
        if (deletedId != null) {
          unawaited(db.deleteProduct(deletedId));
        }
      case 'categories.updated':
        final list = decoded['categories'] as List<dynamic>? ?? [];
        unawaited(
          db.replaceCategories(list.map((e) => MenuCategory.fromJson(e as Map<String, dynamic>)).toList()),
        );
      case 'floor.updated':
        final floorJson = decoded['floor'];
        if (floorJson is Map<String, dynamic>) {
          onFloor?.call(FloorPlan.fromJson(floorJson));
        }
      case 'stock.updated':
        final id = decoded['product_id'] as String?;
        final qty = (decoded['new_qty'] as num?)?.toInt();
        if (id != null && qty != null) {
          unawaited(db.updateStockQty(id, qty));
        }
      case 'ingredients.updated':
        final list = decoded['ingredients'] as List<dynamic>? ?? [];
        unawaited(
          db.replaceIngredients(
            list.map((e) => Ingredient.fromJson(e as Map<String, dynamic>)).toList(),
          ),
        );
      case 'ingredient.stock.updated':
        final ingId = decoded['ingredient_id'] as String?;
        final ingQty = (decoded['new_qty'] as num?)?.toDouble();
        if (ingId != null && ingQty != null) {
          unawaited(db.updateIngredientQty(ingId, ingQty));
        }
      case 'recipes.updated':
        final productId = decoded['product_id'] as String?;
        final recipesJson = decoded['recipes'] as List<dynamic>? ?? [];
        if (productId != null) {
          unawaited(
            db.replaceRecipesForProduct(
              productId,
              recipesJson.map((e) => Recipe.fromJson(e as Map<String, dynamic>)).toList(),
            ),
          );
        }
      case 'order.created':
      case 'order.updated':
      case 'order.cancelled':
        final orderJson = decoded['order'];
        if (orderJson is Map) {
          // Must await upsert (or catch its Future). unawaited alone lets FK
          // failures surface as "Uncaught async error" on kitchen/waiter.
          unawaited(() async {
            try {
              final order = Order.fromJson(Map<String, dynamic>.from(orderJson));
              await db.upsertOrderFromHost(order);
              if (type == 'order.created') {
                onOrderCreated?.call(order);
              }
            } catch (e) {
              // ignore: avoid_print
              print('[TillSync] ws order upsert failed: $e');
            }
          }());
        }
      case 'order.kitchen':
        final orderId = decoded['order_id']?.toString();
        final status = decoded['kitchen_status']?.toString();
        if (orderId != null && status != null) {
          unawaited(() async {
            try {
              final existing = await db.getOrder(orderId);
              if (existing == null) return;
              await db.upsertOrderFromHost(
                existing.copyWith(
                  kitchenStatus: KitchenStatus.fromName(status),
                  kitchenStartedAt: status == 'preparing'
                      ? (decoded['at']?.toString() ?? existing.kitchenStartedAt)
                      : existing.kitchenStartedAt,
                  kitchenReadyAt: status == 'ready'
                      ? (decoded['at']?.toString() ?? existing.kitchenReadyAt)
                      : existing.kitchenReadyAt,
                  kitchenServedAt: status == 'served'
                      ? (decoded['at']?.toString() ?? existing.kitchenServedAt)
                      : existing.kitchenServedAt,
                ),
              );
            } catch (_) {}
          }());
        }
      case 'users.updated':
        final list = decoded['users'] as List<dynamic>? ?? [];
        unawaited(
          db.replaceUsers(list.map((e) => StaffUser.fromJson(e as Map<String, dynamic>)).toList()),
        );
    }
  }

  Future<void> _handleAck(Map<String, dynamic> decoded) async {
    final id = decoded['id'] as String?;
    final status = decoded['status'] as String?;
    if (id == null || id.isEmpty) return;
    if (isSuccessfulSyncAck(status)) {
      await db.markOutboxSynced(id);
      final orderJson = decoded['order'];
      if (orderJson is Map) {
        try {
          await db.upsertOrderFromHost(Order.fromJson(Map<String, dynamic>.from(orderJson)));
        } catch (_) {}
      }
    } else {
      await db.markOutboxAttempt(id, failedPermanently: false);
    }
    _inFlight.remove(id);
    await _emitCounts();
  }

  Future<void> _catchUp() async {
    try {
      final products = await api.fetchProducts();
      // Host answered — keep link online even if local SQLite is busy applying data.
      _hostReachable = true;
      _failStreak = 0;
      _offlineGrace?.cancel();
      _setLink(LinkState.online);

      try {
        await db.replaceCatalog(products);
      } catch (e) {
        // ignore: avoid_print
        print('[TillSync] catch-up catalog failed: $e');
      }
      try {
        final cats = await api.fetchCategories();
        await db.replaceCategories(cats);
      } catch (_) {}
      try {
        final ings = await api.fetchIngredients(includeInactive: true);
        await db.replaceIngredients(ings);
      } catch (_) {}
      try {
        final recipes = await api.fetchAllRecipes();
        await db.replaceRecipes(recipes);
      } catch (_) {}
      try {
        final floor = await api.fetchFloor();
        onFloor?.call(floor);
      } catch (_) {}
      try {
        final staff = await api.fetchLoginCache();
        await db.replaceUsers(staff);
      } catch (_) {}
      final today = DateTime.now();
      final from = DateTime(today.year, today.month, today.day).subtract(const Duration(days: 14));
      String ymd(DateTime d) =>
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      List<Order> orders = const [];
      try {
        orders = await api.fetchOrders(
          from: ymd(from),
          to: ymd(today),
        );
      } catch (e) {
        // ignore: avoid_print
        print('[TillSync] catch-up fetchOrders failed: $e');
      }
      final hostIds = <String>{for (final order in orders) order.id};
      if (orders.isNotEmpty) {
        try {
          await db.upsertOrdersFromHost(orders);
        } catch (e) {
          // ignore: avoid_print
          print('[TillSync] catch-up order upsert failed: $e');
          for (final order in orders) {
            try {
              await db.upsertOrderFromHost(order);
            } catch (err) {
              // ignore: avoid_print
              print('[TillSync] upsertOrderFromHost failed for ${order.id}: $err');
            }
          }
        }
      }

      try {
        final unsynced = await db.unsyncedOutbox();
        final keepIds = <String>{};
        for (final row in unsynced) {
          if (row.entityType != 'order') continue;
          try {
            final decoded = jsonDecode(row.payload);
            if (decoded is Map && decoded['id'] is String) {
              keepIds.add(decoded['id'] as String);
            }
          } catch (_) {}
        }
        await db.purgeGhostOrdersForDay(
          dayYmd: ymd(today),
          hostOrderIds: hostIds,
          keepIds: keepIds,
        );
      } catch (_) {}

      try {
        await db.pruneStaleOrders();
        await db.pruneSyncedOutbox();
      } catch (_) {}

      _hostReachable = true;
      _setLink(LinkState.online);
    } catch (e) {
      // Network/API failure only. Never flip offline for local DB lock errors —
      // health + WS own reachability.
      // ignore: avoid_print
      print('[TillSync] catch-up aborted: $e');
    }
  }

  Future<void> _flushOutbox() async {
    if (_flushing) return;
    _flushing = true;
    if (_userId != null && _role != null) {
      api.setAuth(userId: _userId!, role: _role!);
    }
    try {
      final pending = await db.pendingOutbox();
      for (final row in pending) {
        if (_inFlight.contains(row.id)) continue;
        _inFlight.add(row.id);
        try {
          final decoded = jsonDecode(row.payload);
          if (decoded is! Map) {
            throw StateError('Bad outbox payload');
          }
          await _flushViaRest(row.entityType, Map<String, dynamic>.from(decoded));
          await db.markOutboxSynced(row.id);
          _inFlight.remove(row.id);
        } catch (e) {
          _inFlight.remove(row.id);
          final nextRetry = row.retryCount + 1;
          final failNow = shouldFailOutboxPermanently(
            nextRetryCount: nextRetry,
            isPermanentError: isPermanentSyncError(e),
          );
          await db.markOutboxAttempt(row.id, failedPermanently: failNow);
          if (failNow && row.entityType == 'order') {
            try {
              final decoded = jsonDecode(row.payload);
              if (decoded is Map && decoded['id'] is String) {
                await db.restockOrder(decoded['id'] as String);
              }
            } catch (_) {}
          }
        }
      }
      await _emitCounts();
    } finally {
      _flushing = false;
    }
  }

  Future<void> _flushViaRest(String entityType, Map<String, dynamic> payload) async {
    if (entityType == 'order') {
      final order = await api.syncOrder(payload);
      if (order != null) {
        try {
          await db.upsertOrderFromHost(order);
        } catch (_) {}
      }
    } else {
      throw StateError('Unknown entity_type $entityType');
    }
  }

  void _send(Map<String, dynamic> message) {
    if (!_wsOpen) return;
    try {
      _channel?.sink.add(jsonEncode(message));
    } catch (_) {}
  }

  void _setLink(LinkState next) {
    _link = next;
    unawaited(_emitCounts());
  }

  Future<void> _emitCounts() async {
    try {
      final pending = await db.pendingOutbox();
      final failed = pending.where((r) => r.status == 'failed').length;
      onStatus(
        SyncSnapshot(
          link: _link,
          pendingCount: pending.length,
          failedCount: failed,
        ),
      );
    } catch (_) {
      onStatus(SyncSnapshot(link: _link, pendingCount: 0, failedCount: 0));
    }
  }
}
