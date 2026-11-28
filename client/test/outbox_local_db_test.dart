import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tillsync_client/data/local_db/app_database.dart';
import 'package:tillsync_client/data/local_db/local_db.dart';
import 'package:tillsync_client/domain/outbox_policy.dart';

void main() {
  late LocalDb db;

  setUp(() {
    db = LocalDb(database: AppDatabase.forTesting(NativeDatabase.memory()));
  });

  tearDown(() async {
    await db.close();
  });

  Map<String, dynamic> orderPayload(String id) => {
        'id': id,
        'placed_by_user_id': 'u1',
        'total_cents': 500,
        'items': [
          {
            'id': 'line-1',
            'product_id': 'p1',
            'qty': 1,
            'unit_price_cents': 500,
          }
        ],
      };

  test('insertToOutbox queues a pending row', () async {
    await db.insertToOutbox(
      id: 'ord-1',
      entityType: 'order',
      payload: orderPayload('ord-1'),
    );

    final pending = await db.pendingOutbox();
    expect(pending, hasLength(1));
    expect(pending.first.id, 'ord-1');
    expect(pending.first.status, 'pending');
    expect(pending.first.retryCount, 0);
    expect(jsonDecode(pending.first.payload)['id'], 'ord-1');
  });

  test('markOutboxSynced removes row from pending/unsynced', () async {
    await db.insertToOutbox(
      id: 'ord-2',
      entityType: 'order',
      payload: orderPayload('ord-2'),
    );
    await db.markOutboxSynced('ord-2');

    expect(await db.pendingOutbox(), isEmpty);
    final unsynced = await db.unsyncedOutbox();
    expect(unsynced.where((r) => isUnsyncedOutboxStatus(r.status)), isEmpty);
  });

  test('markOutboxAttempt increments retry and can mark failed', () async {
    await db.insertToOutbox(
      id: 'ord-3',
      entityType: 'order',
      payload: orderPayload('ord-3'),
    );

    await db.markOutboxAttempt('ord-3', failedPermanently: false);
    var row = (await db.pendingOutbox()).single;
    expect(row.retryCount, 1);
    expect(row.status, 'pending');

    await db.markOutboxAttempt('ord-3', failedPermanently: true);
    expect(await db.pendingOutbox(), isEmpty);
    final failed = await db.unsyncedOutbox();
    expect(failed, hasLength(1));
    expect(failed.first.status, 'failed');
    expect(failed.first.retryCount, 2);
  });

  test('retryFailed requeues failed rows as pending with retryCount 0', () async {
    await db.insertToOutbox(
      id: 'ord-4',
      entityType: 'order',
      payload: orderPayload('ord-4'),
    );
    await db.markOutboxAttempt('ord-4', failedPermanently: true);
    expect((await db.unsyncedOutbox()).single.status, 'failed');

    await db.retryFailed();
    final pending = await db.pendingOutbox();
    expect(pending, hasLength(1));
    expect(pending.first.status, 'pending');
    expect(pending.first.retryCount, 0);
  });

  test('insertOnConflictUpdate resets a row back to pending', () async {
    await db.insertToOutbox(
      id: 'ord-5',
      entityType: 'order',
      payload: orderPayload('ord-5'),
    );
    await db.markOutboxAttempt('ord-5', failedPermanently: true);

    await db.insertToOutbox(
      id: 'ord-5',
      entityType: 'order',
      payload: {...orderPayload('ord-5'), 'note': 'retry'},
    );

    final pending = await db.pendingOutbox();
    expect(pending, hasLength(1));
    expect(pending.first.status, 'pending');
    expect(pending.first.retryCount, 0);
    expect(jsonDecode(pending.first.payload)['note'], 'retry');
  });
}
