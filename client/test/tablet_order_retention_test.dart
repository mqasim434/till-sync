import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tillsync_client/data/local_db/app_database.dart' hide Order;
import 'package:tillsync_client/data/local_db/local_db.dart';
import 'package:tillsync_client/domain/local_day.dart';
import 'package:tillsync_client/domain/models/models.dart';

void main() {
  late LocalDb db;

  setUp(() {
    db = LocalDb(database: AppDatabase.forTesting(NativeDatabase.memory()));
  });

  tearDown(() async {
    await db.close();
  });

  Order order({
    required String id,
    required String createdAt,
    String? syncedAt,
  }) {
    return Order(
      id: id,
      placedByUserId: 'u1',
      status: 'placed',
      totalCents: 500,
      createdAt: createdAt,
      syncedAt: syncedAt,
    );
  }

  test('local day helper uses the local calendar date', () {
    final local = DateTime(2026, 12, 20, 1, 15);
    expect(localDayYmd(local), '2026-12-20');
    expect(orderCreatedOnLocalDay(local.toUtc().toIso8601String(), '2026-12-20'), isTrue);
  });

  test('tablet prune removes old synced orders and keeps today', () async {
    final today = DateTime.now();
    final old = today.subtract(const Duration(days: 10));
    await db.upsertOrderFromHost(
      order(
        id: 'today-1',
        createdAt: today.toUtc().toIso8601String(),
        syncedAt: today.toUtc().toIso8601String(),
      ),
    );
    await db.upsertOrderFromHost(
      order(
        id: 'old-1',
        createdAt: old.toUtc().toIso8601String(),
        syncedAt: old.toUtc().toIso8601String(),
      ),
    );

    final removed = await db.pruneTabletOrdersToToday();
    expect(removed, 1);

    final kept = await db.watchOrders().first;
    expect(kept.map((o) => o.id), ['today-1']);
  });

  test('tablet prune keeps an old order that is still waiting to sync', () async {
    final old = DateTime.now().subtract(const Duration(days: 4));
    await db.upsertOrderFromHost(
      order(
        id: 'pending-old',
        createdAt: old.toUtc().toIso8601String(),
      ),
    );
    await db.insertToOutbox(
      id: 'pending-old',
      entityType: 'order',
      payload: {
        'id': 'pending-old',
        'placed_by_user_id': 'u1',
        'total_cents': 500,
        'items': <Map<String, dynamic>>[],
      },
    );

    final removed = await db.pruneTabletOrdersToToday();
    expect(removed, 0);

    final kept = await db.watchOrders().first;
    expect(kept.map((o) => o.id), ['pending-old']);
  });

  test('business day window keeps orders after midnight until day end', () async {
    final started = DateTime.now().subtract(const Duration(hours: 10)).toUtc().toIso8601String();
    final beforeMidnight = DateTime.now().subtract(const Duration(hours: 3));
    await db.upsertOrderFromHost(
      order(
        id: 'late-1',
        createdAt: beforeMidnight.toUtc().toIso8601String(),
        syncedAt: beforeMidnight.toUtc().toIso8601String(),
      ),
    );

    final visible = await db.watchOrders(todayOnly: true, businessDayStartedAt: started).first;
    expect(visible.map((o) => o.id), ['late-1']);

    final removed = await db.pruneTabletOrdersToToday(businessDayStartedAt: started);
    expect(removed, 0);
  });

  test('todayOnly watch hides old synced orders already on the device', () async {
    final today = DateTime.now();
    final old = today.subtract(const Duration(days: 8));
    await db.upsertOrderFromHost(
      order(
        id: 'today-2',
        createdAt: today.toUtc().toIso8601String(),
        syncedAt: today.toUtc().toIso8601String(),
      ),
    );
    await db.upsertOrderFromHost(
      order(
        id: 'old-2',
        createdAt: old.toUtc().toIso8601String(),
        syncedAt: old.toUtc().toIso8601String(),
      ),
    );

    final visible = await db.watchOrders(todayOnly: true).first;
    expect(visible.map((o) => o.id), ['today-2']);

    final all = await db.watchOrders().first;
    expect(all.map((o) => o.id).toSet(), {'today-2', 'old-2'});
  });
}
