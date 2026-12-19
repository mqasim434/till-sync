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
  TextColumn get tableId => text().named('table_id').nullable()();
  TextColumn get status => text()();
  IntColumn get totalCents => integer().named('total_cents')();
  IntColumn get serviceChargeCents => integer().named('service_charge_cents').withDefault(const Constant(0))();
  TextColumn get note => text().nullable()();
  TextColumn get createdAt => text().named('created_at')();
  TextColumn get cancelledAt => text().named('cancelled_at').nullable()();
  TextColumn get cancelledByUserId => text().named('cancelled_by_user_id').nullable()();
  TextColumn get syncedAt => text().named('synced_at').nullable()();
  TextColumn get printedAt => text().named('printed_at').nullable()();
  TextColumn get source => text().withDefault(const Constant('tablet'))();
  TextColumn get orderType => text().named('order_type').withDefault(const Constant('dine_in'))();
  TextColumn get paymentStatus =>
      text().named('payment_status').withDefault(const Constant('unpaid'))();
  TextColumn get paidAt => text().named('paid_at').nullable()();
  IntColumn get displayNo => integer().named('display_no').nullable()();
  TextColumn get kitchenStatus =>
      text().named('kitchen_status').withDefault(const Constant('queued'))();
  TextColumn get kitchenStartedAt => text().named('kitchen_started_at').nullable()();
  TextColumn get kitchenReadyAt => text().named('kitchen_ready_at').nullable()();
  TextColumn get kitchenServedAt => text().named('kitchen_served_at').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class OrderItems extends Table {
  TextColumn get id => text()();
  TextColumn get orderId => text().named('order_id').references(Orders, #id)();
  // No FK to products — host lines can reference catalog rows the client has
  // not synced yet (or soft-removed). Matches server (product FKs dropped).
  TextColumn get productId => text().named('product_id')();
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
  TextColumn get station => text().nullable()();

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

class Ingredients extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get unit => text()();
  RealColumn get stockQty => real().named('stock_qty').withDefault(const Constant(0.0))();
  RealColumn get lowStockQty => real().named('low_stock_qty').withDefault(const Constant(0.0))();
  IntColumn get active => integer().withDefault(const Constant(1))();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Recipes extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text().named('product_id')();
  TextColumn get variantId => text().named('variant_id').nullable()();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class RecipeLines extends Table {
  TextColumn get id => text()();
  TextColumn get recipeId => text().named('recipe_id')();
  TextColumn get ingredientId => text().named('ingredient_id')();
  RealColumn get qty => real()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    Users,
    Products,
    Orders,
    OrderItems,
    StockMovements,
    Categories,
    Outbox,
    Ingredients,
    Recipes,
    RecipeLines,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  /// In-memory DB for unit tests (no path_provider / disk).
  AppDatabase.forTesting(QueryExecutor e) : super(e);

  @override
  int get schemaVersion => 17;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _ensurePerfIndexes(this);
        },
        onUpgrade: (m, from, to) async {
          // Additive only — never wipe local orders/outbox on upgrade.
          Future<void> tryAlter(String sql) async {
            try {
              await customStatement(sql);
            } catch (_) {
              // Column already exists or table missing (createAll below).
            }
          }

          final tables = await customSelect(
            "SELECT name FROM sqlite_master WHERE type='table' AND name='orders'",
          ).get();
          if (tables.isEmpty) {
            await m.createAll();
            await _ensurePerfIndexes(this);
            return;
          }

          if (from < 13) {
            await tryAlter('ALTER TABLE orders ADD COLUMN table_id TEXT');
            await tryAlter(
              "ALTER TABLE orders ADD COLUMN payment_status TEXT NOT NULL DEFAULT 'unpaid'",
            );
            await tryAlter('ALTER TABLE orders ADD COLUMN paid_at TEXT');
            await tryAlter('ALTER TABLE orders ADD COLUMN display_no INTEGER');
            await tryAlter(
              "ALTER TABLE orders ADD COLUMN order_type TEXT NOT NULL DEFAULT 'dine_in'",
            );
            await tryAlter(
              'ALTER TABLE orders ADD COLUMN service_charge_cents INTEGER NOT NULL DEFAULT 0',
            );
            await tryAlter(
              "ALTER TABLE orders ADD COLUMN source TEXT NOT NULL DEFAULT 'tablet'",
            );
          }
          if (from < 14) {
            await m.createTable(ingredients);
            await m.createTable(recipes);
            await m.createTable(recipeLines);
          }
          if (from < 15) {
            await tryAlter(
              "ALTER TABLE orders ADD COLUMN kitchen_status TEXT NOT NULL DEFAULT 'queued'",
            );
            await tryAlter('ALTER TABLE orders ADD COLUMN kitchen_started_at TEXT');
            await tryAlter('ALTER TABLE orders ADD COLUMN kitchen_ready_at TEXT');
            await tryAlter('ALTER TABLE orders ADD COLUMN kitchen_served_at TEXT');
            await tryAlter('ALTER TABLE categories ADD COLUMN station TEXT');
          }
          if (from < 16) {
            await _ensurePerfIndexes(this);
          }
          if (from < 17) {
            await _dropOrderItemsProductFk(this);
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          await _ensurePerfIndexes(this);
        },
      );
}

/// Recreate order_items without a products FK so historical sync cannot fail
/// when a line references a product not yet in the local catalog.
Future<void> _dropOrderItemsProductFk(GeneratedDatabase db) async {
  try {
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db.customStatement('DROP TABLE IF EXISTS order_items_new');
    await db.customStatement('''
      CREATE TABLE order_items_new (
        id TEXT NOT NULL PRIMARY KEY,
        order_id TEXT NOT NULL REFERENCES orders (id),
        product_id TEXT NOT NULL,
        qty INTEGER NOT NULL,
        unit_price_cents INTEGER NOT NULL,
        variant_name TEXT
      )
    ''');
    await db.customStatement('''
      INSERT INTO order_items_new (id, order_id, product_id, qty, unit_price_cents, variant_name)
      SELECT id, order_id, product_id, qty, unit_price_cents, variant_name FROM order_items
    ''');
    await db.customStatement('DROP TABLE order_items');
    await db.customStatement('ALTER TABLE order_items_new RENAME TO order_items');
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_order_items_order_id ON order_items(order_id)',
    );
  } catch (_) {
    // Already migrated or empty install.
  } finally {
    try {
      await db.customStatement('PRAGMA foreign_keys = ON');
    } catch (_) {}
  }
}

Future<void> _ensurePerfIndexes(GeneratedDatabase db) async {
  Future<void> idx(String sql) async {
    try {
      await db.customStatement(sql);
    } catch (_) {}
  }

  await idx('CREATE INDEX IF NOT EXISTS idx_orders_created_at ON orders(created_at)');
  await idx('CREATE INDEX IF NOT EXISTS idx_orders_payment_status ON orders(payment_status)');
  await idx('CREATE INDEX IF NOT EXISTS idx_orders_kitchen_status ON orders(kitchen_status)');
  await idx('CREATE INDEX IF NOT EXISTS idx_order_items_order_id ON order_items(order_id)');
  await idx('CREATE INDEX IF NOT EXISTS idx_outbox_status ON outbox(status)');
  await idx('CREATE INDEX IF NOT EXISTS idx_stock_movements_order_id ON stock_movements(order_id)');
  await idx('CREATE INDEX IF NOT EXISTS idx_recipes_product_id ON recipes(product_id)');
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
        // Startup catch-up + booth refresh can contend; wait longer than default.
        raw.execute('PRAGMA busy_timeout=30000;');
        raw.execute('PRAGMA synchronous=NORMAL;');
      },
    );
  });
}
