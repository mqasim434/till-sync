import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'app_database.g.dart';

class Users extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get pinHash => text().named('pin_hash').nullable()();
  TextColumn get role => text()();
  IntColumn get active => integer().withDefault(const Constant(1))();
  TextColumn get createdAt => text().named('created_at')();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Products extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get sku => text().nullable().unique()();
  IntColumn get priceCents => integer().named('price_cents')();
  IntColumn get stockQty => integer().named('stock_qty').withDefault(const Constant(0))();
  TextColumn get category => text().nullable()();
  TextColumn get description => text().nullable()();
  TextColumn get imageUrl => text().named('image_url').nullable()();
  IntColumn get available => integer().withDefault(const Constant(1))();
  IntColumn get trackQty => integer().named('track_qty').withDefault(const Constant(1))();
  TextColumn get variants => text().nullable()();
  IntColumn get deleted => integer().withDefault(const Constant(0))();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Orders extends Table {
  TextColumn get id => text()();
  TextColumn get placedByUserId => text().named('placed_by_user_id')();
  TextColumn get tableNumber => text().named('table_number').nullable()();
  TextColumn get status => text()();
  IntColumn get totalCents => integer().named('total_cents')();
  IntColumn get serviceChargeCents => integer().named('service_charge_cents').withDefault(const Constant(0))();
  TextColumn get note => text().nullable()();
  TextColumn get createdAt => text().named('created_at')();
  TextColumn get cancelledAt => text().named('cancelled_at').nullable()();
  TextColumn get cancelledByUserId => text().named('cancelled_by_user_id').nullable()();
  TextColumn get syncedAt => text().named('synced_at').nullable()();
  TextColumn get source => text().withDefault(const Constant('tablet'))();
  IntColumn get displayNo => integer().named('display_no').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class OrderItems extends Table {
  TextColumn get id => text()();
  TextColumn get orderId => text().named('order_id').references(Orders, #id)();
  TextColumn get productId => text().named('product_id').references(Products, #id)();
  IntColumn get qty => integer()();
  IntColumn get unitPriceCents => integer().named('unit_price_cents')();
  TextColumn get variantName => text().named('variant_name').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class StockMovements extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text().named('product_id')();
  IntColumn get delta => integer()();
  TextColumn get reason => text()();
  TextColumn get orderId => text().named('order_id').nullable()();
  TextColumn get createdAt => text().named('created_at')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get sortOrder => integer().named('sort_order').withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Outbox extends Table {
  TextColumn get id => text()();
  TextColumn get entityType => text().named('entity_type')();
  TextColumn get payload => text()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get retryCount => integer().named('retry_count').withDefault(const Constant(0))();
  TextColumn get createdAt => text().named('created_at')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(tables: [Users, Products, Orders, OrderItems, StockMovements, Categories, Outbox])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  @override
  int get schemaVersion => 9;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          // Child tables first so leftover v1 rows cannot block DROP TABLE.
          for (final name in [
            'order_items',
            'stock_movements',
            'outbox',
            'orders',
            'products',
            'users',
            'categories',
          ]) {
            await customStatement('DROP TABLE IF EXISTS "$name"');
          }
          await m.createAll();
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationSupportDirectory();
    final file = File(p.join(dir.path, 'tillsync_client.sqlite'));
    return NativeDatabase.createInBackground(
      file,
      setup: (raw) {
        raw.execute('PRAGMA journal_mode=WAL;');
        // Keep FKs off until after migrations. Enabling them here makes
        // DROP TABLE products fail with SqliteException 787.
        raw.execute('PRAGMA foreign_keys=OFF;');
        raw.execute('PRAGMA busy_timeout=5000;');
      },
    );
  });
}
