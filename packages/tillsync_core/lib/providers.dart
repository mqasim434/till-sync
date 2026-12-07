import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_kind.dart';
import 'data/api/api_client.dart';
import 'data/api/discovery_service.dart';
import 'data/audio/order_alert_player.dart';
import 'data/local_db/local_db.dart';
import 'data/prefs/app_prefs.dart';
import 'data/sync/sync_engine.dart';
import 'domain/license/license_models.dart';
import 'domain/models/models.dart';
import 'host_process.dart';

final appPrefsProvider = Provider<AppPrefs>((ref) {
  throw UnimplementedError('AppPrefs must be overridden in main()');
});

final localDbProvider = Provider<LocalDb>((ref) {
  throw UnimplementedError('LocalDb must be overridden in main()');
});

final hostProcessProvider = Provider<HostProcess>((ref) {
  throw UnimplementedError('HostProcess must be overridden in main()');
});

final apiClientProvider = Provider<ApiClient>((ref) {
  final api = ApiClient();
  final prefs = ref.read(appPrefsProvider);
  final deviceId = prefs.ensureDeviceId();
  final app = switch (tillsyncAppId) {
    TillSyncAppId.admin => 'counter',
    TillSyncAppId.waiter => 'waiter',
    TillSyncAppId.kitchen => 'kitchen',
    TillSyncAppId.display => 'display',
  };
  api.setDeviceHeaders(deviceId: deviceId, app: app);
  return api;
});
final discoveryProvider = Provider<DiscoveryService>((ref) => DiscoveryService());

final sessionProvider = NotifierProvider<SessionNotifier, DeviceSession>(SessionNotifier.new);

final licenseProvider = NotifierProvider<LicenseNotifier, LicenseInfo>(LicenseNotifier.new);

class LicenseNotifier extends Notifier<LicenseInfo> {
  @override
  LicenseInfo build() => LicenseInfo.unlicensed();

  Future<void> refresh() async {
    final session = ref.read(sessionProvider);
    if (!session.isPaired || session.hostBaseUrl == null) return;
    try {
      final api = ref.read(apiClientProvider);
      api.setBaseUrl(session.hostBaseUrl!);
      state = await api.fetchLicense();
    } catch (_) {
      // Keep last known state offline.
    }
  }

  void replace(LicenseInfo info) => state = info;
}

final modulesProvider = NotifierProvider<ModulesNotifier, List<ModuleInfo>>(ModulesNotifier.new);

class ModulesNotifier extends Notifier<List<ModuleInfo>> {
  @override
  List<ModuleInfo> build() => const [];

  Future<void> refresh() async {
    final session = ref.read(sessionProvider);
    if (!session.isPaired || session.hostBaseUrl == null) return;
    try {
      final api = ref.read(apiClientProvider);
      api.setBaseUrl(session.hostBaseUrl!);
      state = await api.fetchModules();
    } catch (_) {}
  }

  bool isActive(String moduleId) {
    final match = state.where((m) => m.id == moduleId);
    if (match.isEmpty) {
      // Before catalog loads, fall back to license module list.
      return ref.read(licenseProvider).modules.contains(moduleId);
    }
    return match.first.isActive;
  }
}

/// Seed Settings search when opening from an add-on tile.
final settingsSearchSeedProvider = StateProvider<String?>((ref) => null);

class SessionNotifier extends Notifier<DeviceSession> {
  @override
  DeviceSession build() => ref.read(appPrefsProvider).read();

  Future<void> setHost(String baseUrl, {String? hostId}) async {
    final next = state.copyWith(
      hostBaseUrl: baseUrl,
      hostId: hostId ?? state.hostId,
    );
    await _persist(next);
  }

  /// Persist a rediscovered endpoint (new IP, same venue host_id).
  Future<void> setHostEndpoint(HostEndpoint endpoint) async {
    final next = state.copyWith(
      hostBaseUrl: endpoint.baseUrl,
      hostId: endpoint.hostId ?? state.hostId,
    );
    await _persist(next);
  }

  Future<void> login({
    required String userId,
    required String name,
    required UserRole role,
    List<String>? allowedModules,
  }) async {
    final next = state.copyWith(
      userId: userId,
      name: name,
      role: role,
      allowedModules: allowedModules,
      clearAllowedModules: allowedModules == null,
    );
    await _persist(next);
  }

  Future<void> logout() async {
    final next = state.copyWith(clearUser: true);
    await _persist(next);
  }

  Future<void> clearHost() async {
    final next = state.copyWith(clearHost: true, clearUser: true);
    await _persist(next);
  }

  Future<void> setDisplayToken(String token) async {
    final next = state.copyWith(displayToken: token);
    await _persist(next);
  }

  Future<void> clearDisplayToken() async {
    final next = state.copyWith(clearDisplayToken: true);
    await _persist(next);
  }

  Future<void> _persist(DeviceSession next) async {
    state = next;
    await ref.read(appPrefsProvider).save(next);
  }
}

final productsProvider = StreamProvider<List<Product>>((ref) {
  return ref.watch(localDbProvider).watchProducts();
});

final categoriesProvider = StreamProvider<List<MenuCategory>>((ref) {
  return ref.watch(localDbProvider).watchCategories();
});

final floorPlanProvider = StateNotifierProvider<FloorPlanNotifier, FloorPlan>((ref) {
  return FloorPlanNotifier();
});

class FloorPlanNotifier extends StateNotifier<FloorPlan> {
  FloorPlanNotifier() : super(const FloorPlan());

  void replace(FloorPlan plan) => state = plan;
}

final ordersProvider = StreamProvider<List<Order>>((ref) {
  return ref.watch(localDbProvider).watchOrders();
});

/// Remote (waiter / other device) orders that the counter has not dismissed yet.
class IncomingOrderAlertsState {
  const IncomingOrderAlertsState({
    this.unread = const [],
    this.epoch = 0,
  });

  final List<Order> unread;
  /// Bumps on every new alert so UI can toast even if the list was cleared.
  final int epoch;

  Order? get latest => unread.isEmpty ? null : unread.first;
  int get count => unread.length;
}

class IncomingOrderAlertsNotifier extends Notifier<IncomingOrderAlertsState> {
  @override
  IncomingOrderAlertsState build() => const IncomingOrderAlertsState();

  void push(Order order) {
    final rest = state.unread.where((o) => o.id != order.id);
    state = IncomingOrderAlertsState(
      unread: [order, ...rest].take(30).toList(growable: false),
      epoch: state.epoch + 1,
    );
  }

  void dismiss(String orderId) {
    state = IncomingOrderAlertsState(
      unread: state.unread.where((o) => o.id != orderId).toList(growable: false),
      epoch: state.epoch,
    );
  }

  void clear() {
    if (state.unread.isEmpty) return;
    state = IncomingOrderAlertsState(unread: const [], epoch: state.epoch);
  }
}

final incomingOrderAlertsProvider =
    NotifierProvider<IncomingOrderAlertsNotifier, IncomingOrderAlertsState>(
  IncomingOrderAlertsNotifier.new,
);

final ingredientsProvider = StreamProvider<List<Ingredient>>((ref) {
  return ref.watch(localDbProvider).watchIngredients();
});

final recipesProvider = StreamProvider<List<Recipe>>((ref) {
  return ref.watch(localDbProvider).watchRecipes();
});

final pendingCountProvider = StreamProvider<int>((ref) {
  return ref.watch(localDbProvider).watchPendingCount();
});

final failedCountProvider = StreamProvider<int>((ref) {
  return ref.watch(localDbProvider).watchFailedCount();
});

final linkStateProvider = StateProvider<LinkState>((ref) => LinkState.connecting);

final connectionStatusProvider = Provider<SyncSnapshot>((ref) {
  final link = ref.watch(linkStateProvider);
  final pending = ref.watch(pendingCountProvider).maybeWhen(data: (v) => v, orElse: () => 0);
  final failed = ref.watch(failedCountProvider).maybeWhen(data: (v) => v, orElse: () => 0);
  return SyncSnapshot(link: link, pendingCount: pending, failedCount: failed);
});

final cartProvider = NotifierProvider<CartNotifier, List<CartLine>>(CartNotifier.new);

class CartNotifier extends Notifier<List<CartLine>> {
  @override
  List<CartLine> build() => [];

  void add(Product product, {ProductVariant? variant}) {
    if (!product.available) return;
    // Soft stock gate is enforced at place-order (warning + required note), not here.
    final index = state.indexWhere((l) => l.product.id == product.id && l.variant?.id == variant?.id);
    if (index == -1) {
      state = [...state, CartLine(product: product, qty: 1, variant: variant)];
      return;
    }
    final current = state[index];
    final next = [...state];
    next[index] = current.copyWith(qty: current.qty + 1);
    state = next;
  }

  void setQty(String lineKey, int qty) {
    if (qty <= 0) {
      state = state.where((l) => l.lineKey != lineKey).toList();
      return;
    }
    state = [
      for (final line in state)
        if (line.lineKey == lineKey) line.copyWith(qty: qty) else line,
    ];
  }

  void clear() => state = [];

  void replaceAll(List<CartLine> lines) => state = List<CartLine>.from(lines);

  int get subtotalCents => state.fold(0, (sum, line) => sum + line.lineTotalCents);
}

final taxBpsProvider = StateProvider<int>((ref) => 0);
final currencyProvider = StateProvider<String>((ref) => 'PKR');
final serviceChargeModeProvider = StateProvider<ServiceChargeMode>((ref) => ServiceChargeMode.manual);
final serviceChargeBpsProvider = StateProvider<int>((ref) => 0);

final adminSectionProvider = StateProvider<AdminSection>((ref) => AdminSection.booth);

final syncControllerProvider = Provider<SyncController>((ref) {
  final controller = SyncController(ref);
  ref.onDispose(controller.dispose);
  return controller;
});

class SyncController {
  SyncController(this._ref) {
    _orderAlert = OrderAlertPlayer();
    if (OrderAlertPlayer.isDesktopAlertSupported) {
      unawaited(_orderAlert.ensureReady());
    }
    _engine = SyncEngine(
      db: _ref.read(localDbProvider),
      api: _ref.read(apiClientProvider),
      onStatus: (snapshot) {
        _ref.read(linkStateProvider.notifier).state = snapshot.link;
      },
      onFloor: (floor) {
        _ref.read(floorPlanProvider.notifier).replace(floor);
      },
      onOrderCreated: (order) {
        final localUserId = _ref.read(sessionProvider).userId;
        // Skip alerts for orders this counter user just placed.
        if (localUserId != null &&
            localUserId.isNotEmpty &&
            order.placedByUserId == localUserId) {
          return;
        }
        _ref.read(incomingOrderAlertsProvider.notifier).push(order);
        unawaited(
          _orderAlert.onRemoteOrderCreated(
            order: order,
            localUserId: localUserId,
          ),
        );
      },
      onRediscover: _rediscover,
      onHostResolved: (endpoint) async {
        await _ref.read(sessionProvider.notifier).setHostEndpoint(endpoint);
      },
      onOnline: () async {
        await _ref.read(licenseProvider.notifier).refresh();
        await _ref.read(modulesProvider.notifier).refresh();
      },
    );
    _listen();
  }

  final Ref _ref;
  late SyncEngine _engine;
  late final OrderAlertPlayer _orderAlert;
  bool _started = false;
  bool _starting = false;
  bool _restartQueued = false;
  String? _activeKey;

  void _listen() {
    _ref.listen<DeviceSession>(sessionProvider, (prev, next) {
      unawaited(_maybeStart(next));
    }, fireImmediately: true);
  }

  Future<HostEndpoint?> _rediscover() async {
    final session = _ref.read(sessionProvider);
    final discovery = _ref.read(discoveryProvider);
    try {
      // Desktop admin: prefer bringing the local host back first.
      try {
        final host = _ref.read(hostProcessProvider);
        if (host.isDesktopHostMachine) {
          final started = await host.ensureRunning();
          if (started) {
            final health = await discovery.fetchHealth(host.localBaseUrl);
            if (health != null && health.ok) {
              if (session.hostId == null ||
                  session.hostId!.isEmpty ||
                  health.hostId == null ||
                  health.hostId == session.hostId) {
                return HostEndpoint(
                  host: '127.0.0.1',
                  port: host.port,
                  hostId: health.hostId ?? session.hostId,
                );
              }
            }
          }
        }
      } catch (_) {}

      return await discovery.discover(
        lastBaseUrl: session.hostBaseUrl,
        expectedHostId: session.hostId,
        timeout: const Duration(seconds: 4),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _maybeStart(DeviceSession session) async {
    if (!session.isPaired || !session.isLoggedIn) return;
    final key = '${session.hostId ?? ''}|${session.hostBaseUrl}|${session.userId}';
    if (_started && _activeKey == key) return;
    if (_starting) {
      _restartQueued = true;
      return;
    }
    _starting = true;
    try {
      final api = _ref.read(apiClientProvider);
      final discovery = _ref.read(discoveryProvider);
      var baseUrl = session.hostBaseUrl;
      var hostId = session.hostId;

      // Desktop: bring local host up before health/sync so Dio "connection refused"
      // is not spammed (and so the IDE debugger does not pause on every attempt).
      try {
        final host = _ref.read(hostProcessProvider);
        if (host.isDesktopHostMachine) {
          final up = await host.ensureRunning();
          if (up && (baseUrl == null || baseUrl.isEmpty || baseUrl.contains('127.0.0.1') || baseUrl.contains('localhost'))) {
            baseUrl = host.localBaseUrl;
            await _ref.read(sessionProvider.notifier).setHost(
                  baseUrl,
                  hostId: hostId,
                );
          }
        }
      } catch (_) {}

      if (baseUrl != null && baseUrl.isNotEmpty) {
        api.setBaseUrl(baseUrl);
      }
      api.setAuth(userId: session.userId!, role: session.role!.name);

      final healthy = baseUrl != null && baseUrl.isNotEmpty && await api.health();
      if (!healthy) {
        final found = await _rediscover();
        if (found != null) {
          baseUrl = found.baseUrl;
          hostId = found.hostId ?? hostId;
          await _ref.read(sessionProvider.notifier).setHostEndpoint(found);
          api.setBaseUrl(baseUrl);
        }
      }

      if (baseUrl == null || baseUrl.isEmpty) return;

      // Capture host_id from health when missing (legacy pair upgrade).
      if (hostId == null || hostId.isEmpty) {
        final health = await discovery.fetchHealth(baseUrl);
        if (health?.hostId != null && health!.hostId!.isNotEmpty) {
          hostId = health.hostId;
          await _ref.read(sessionProvider.notifier).setHost(baseUrl, hostId: hostId);
        }
      }

      final nextKey = '${hostId ?? ''}|$baseUrl|${session.userId}';
      if (_started && _activeKey == nextKey) return;
      await _engine.stop();
      _started = true;
      _activeKey = nextKey;
      await _engine.start(userId: session.userId!, role: session.role!.name, baseUrl: baseUrl);
      try {
        final settings = await api.fetchSettings();
        _ref.read(taxBpsProvider.notifier).state = settings.taxBps;
        _ref.read(currencyProvider.notifier).state = settings.currency;
        _ref.read(serviceChargeModeProvider.notifier).state = settings.serviceChargeMode;
        _ref.read(serviceChargeBpsProvider.notifier).state = settings.serviceChargeBps;
        if ((hostId == null || hostId.isEmpty) && settings.hostId != null) {
          await _ref.read(sessionProvider.notifier).setHost(baseUrl, hostId: settings.hostId);
        }
      } catch (_) {}
      try {
        await _ref.read(licenseProvider.notifier).refresh();
        await _ref.read(modulesProvider.notifier).refresh();
      } catch (_) {}
      try {
        final floor = await api.fetchFloor();
        _ref.read(floorPlanProvider.notifier).replace(floor);
      } catch (_) {}
    } finally {
      _starting = false;
      if (_restartQueued) {
        _restartQueued = false;
        await _maybeStart(_ref.read(sessionProvider));
      }
    }
  }

  Future<void> retryFailed() => _engine.retryFailed();

  Future<void> restart() async {
    _started = false;
    _activeKey = null;
    await _engine.stop();
    await _maybeStart(_ref.read(sessionProvider));
  }

  void dispose() {
    try {
      _ref.read(hostProcessProvider).stopWatchdog();
    } catch (_) {}
    unawaited(_engine.stop());
    unawaited(_orderAlert.dispose());
  }
}
