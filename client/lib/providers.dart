import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/api/api_client.dart';
import 'data/api/discovery_service.dart';
import 'data/local_db/local_db.dart';
import 'data/prefs/app_prefs.dart';
import 'data/sync/sync_engine.dart';
import 'domain/models/models.dart';

final appPrefsProvider = Provider<AppPrefs>((ref) {
  throw UnimplementedError('AppPrefs must be overridden in main()');
});

final localDbProvider = Provider<LocalDb>((ref) {
  throw UnimplementedError('LocalDb must be overridden in main()');
});

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());
final discoveryProvider = Provider<DiscoveryService>((ref) => DiscoveryService());

final sessionProvider = NotifierProvider<SessionNotifier, DeviceSession>(SessionNotifier.new);

class SessionNotifier extends Notifier<DeviceSession> {
  @override
  DeviceSession build() => ref.read(appPrefsProvider).read();

  Future<void> setHost(String baseUrl) async {
    final next = state.copyWith(hostBaseUrl: baseUrl);
    await _persist(next);
  }

  Future<void> login({required String userId, required String name, required UserRole role}) async {
    final next = state.copyWith(userId: userId, name: name, role: role);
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

final ordersProvider = StreamProvider<List<Order>>((ref) {
  return ref.watch(localDbProvider).watchOrders();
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
    if (product.trackQty && product.stockQty <= 0) return;
    final index = state.indexWhere((l) => l.product.id == product.id && l.variant?.id == variant?.id);
    if (index == -1) {
      state = [...state, CartLine(product: product, qty: 1, variant: variant)];
      return;
    }
    final current = state[index];
    if (product.trackQty && current.qty >= product.stockQty) return;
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
    _engine = SyncEngine(
      db: _ref.read(localDbProvider),
      api: _ref.read(apiClientProvider),
      onStatus: (snapshot) {
        _ref.read(linkStateProvider.notifier).state = snapshot.link;
      },
    );
    _listen();
  }

  final Ref _ref;
  late SyncEngine _engine;
  bool _started = false;
  bool _starting = false;
  bool _restartQueued = false;
  String? _activeKey;

  void _listen() {
    _ref.listen<DeviceSession>(sessionProvider, (prev, next) {
      unawaited(_maybeStart(next));
    }, fireImmediately: true);
  }

  Future<void> _maybeStart(DeviceSession session) async {
    if (!session.isPaired || !session.isLoggedIn) return;
    final key = '${session.hostBaseUrl}|${session.userId}';
    if (_started && _activeKey == key) return;
    if (_starting) {
      _restartQueued = true;
      return;
    }
    _starting = true;
    try {
      var baseUrl = session.hostBaseUrl!;
      final api = _ref.read(apiClientProvider)..setBaseUrl(baseUrl);
      api.setAuth(userId: session.userId!, role: session.role!.name);
      if (!await api.health()) {
        const local = 'http://127.0.0.1:3000';
        if (await api.healthAt(local)) {
          baseUrl = local;
          await _ref.read(sessionProvider.notifier).setHost(baseUrl);
        } else {
          try {
            final found = await _ref.read(discoveryProvider).discover();
            if (found != null) {
              baseUrl = found.baseUrl;
              await _ref.read(sessionProvider.notifier).setHost(baseUrl);
            }
          } catch (_) {}
        }
      }

      if (_started && _activeKey == '$baseUrl|${session.userId}') return;
      await _engine.stop();
      _started = true;
      _activeKey = '$baseUrl|${session.userId}';
      await _engine.start(userId: session.userId!, role: session.role!.name, baseUrl: baseUrl);
      try {
        final settings = await api.fetchSettings();
        _ref.read(taxBpsProvider.notifier).state = settings.taxBps;
        _ref.read(currencyProvider.notifier).state = settings.currency;
        _ref.read(serviceChargeModeProvider.notifier).state = settings.serviceChargeMode;
        _ref.read(serviceChargeBpsProvider.notifier).state = settings.serviceChargeBps;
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
    unawaited(_engine.stop());
  }
}
