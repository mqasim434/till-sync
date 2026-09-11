import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../domain/models/models.dart';
import '../api/api_client.dart';
import '../local_db/local_db.dart';

typedef StatusListener = void Function(SyncSnapshot snapshot);

class SyncEngine {
  SyncEngine({
    required this.db,
    required this.api,
    required this.onStatus,
  });

  final LocalDb db;
  final ApiClient api;
  final StatusListener onStatus;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _wsSub;
  Timer? _heartbeat;
  Timer? _outboxTimer;
  Timer? _reconnectTimer;
  Timer? _healthTimer;
  bool _stopped = false;
  bool _wsOpen = false;
  bool _connecting = false;
  bool _hostReachable = false;
  bool _flushing = false;
  int _backoffSeconds = 1;
  String? _userId;
  String? _role;
  String? _wsUrl;
  LinkState _link = LinkState.connecting;
  final _inFlight = <String>{};

  Future<void> start({required String userId, required String role, required String baseUrl}) async {
    _stopped = false;
    _userId = userId;
    _role = role;
    api.setBaseUrl(baseUrl);
    api.setAuth(userId: userId, role: role);
    final uri = Uri.parse(baseUrl);
    final port = uri.hasPort ? uri.port : 3000;
    _wsUrl = 'ws://${uri.host}:$port/ws?user_id=$userId';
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
    await _wsSub?.cancel();
    await _channel?.sink.close();
  }

  Future<void> retryFailed() => db.retryFailed();

  Future<void> _pollHealth() async {
    final ok = await api.health();
    _hostReachable = ok;
    if (ok) {
      if (_link != LinkState.online) _setLink(LinkState.online);
      if (!_wsOpen && !_stopped) unawaited(_connect());
    } else if (!_wsOpen) {
      _setLink(LinkState.offline);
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
      _backoffSeconds = 1;
      _setLink(LinkState.online);
      _heartbeat?.cancel();
      _heartbeat = Timer.periodic(const Duration(seconds: 10), (_) {
        _send({'type': 'heartbeat.ping', 'user_id': _userId});
      });
      _send({'type': 'heartbeat.ping', 'user_id': _userId});
      await _wsSub?.cancel();
      _wsSub = channel.stream.listen(
        _onMessage,
        onDone: _onDisconnected,
        onError: (_) => _onDisconnected(),
      );
      unawaited(_catchUp());
      unawaited(_flushOutbox());
    } catch (_) {
      _onDisconnected();
    } finally {
      _connecting = false;
    }
  }

  void _onDisconnected() {
    _wsOpen = false;
    _heartbeat?.cancel();
    if (!_hostReachable) {
      _setLink(LinkState.offline);
    }
    if (_stopped) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: _backoffSeconds), () => unawaited(_connect()));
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
      case 'stock.updated':
        final id = decoded['product_id'] as String?;
        final qty = decoded['new_qty'] as int?;
        if (id != null && qty != null) {
          unawaited(db.updateStockQty(id, qty));
        }
      case 'order.created':
      case 'order.cancelled':
        final orderJson = decoded['order'];
        if (orderJson is Map<String, dynamic>) {
          unawaited(db.upsertOrderFromHost(Order.fromJson(orderJson)));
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
    if (status == 'synced' || status == 'already_synced') {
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
      await db.replaceCatalog(products);
      try {
        final cats = await api.fetchCategories();
        await db.replaceCategories(cats);
      } catch (_) {}
      try {
        final staff = await api.fetchLoginCache();
        await db.replaceUsers(staff);
      } catch (_) {}
      final today = DateTime.now();
      final from = DateTime(today.year, today.month, today.day).subtract(const Duration(days: 14));
      final orders = await api.fetchOrders(
        from: _ymd(from),
        to: _ymd(today),
      );
      for (final order in orders) {
        await db.upsertOrderFromHost(order);
      }
      _hostReachable = true;
      _setLink(LinkState.online);
    } catch (_) {
      if (!_wsOpen) {
        _hostReachable = false;
      }
    }
  }

  String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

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
        } catch (_) {
          _inFlight.remove(row.id);
          final nextRetry = row.retryCount + 1;
          await db.markOutboxAttempt(row.id, failedPermanently: nextRetry >= 10);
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
    _channel?.sink.add(jsonEncode(message));
  }

  void _setLink(LinkState link) {
    _link = link;
    unawaited(_emitCounts());
  }

  Future<void> _emitCounts() async {
    final pending = await db.pendingOutbox();
    final failed = pending.where((r) => r.status == 'failed').length;
    onStatus(
      SyncSnapshot(
        link: _link,
        pendingCount: pending.length,
        failedCount: failed,
      ),
    );
  }
}
