import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/models.dart' as models;
import 'app_database.dart';

const _uuid = Uuid();

/// Keep recent history locally; older closed orders are pruned on sync.
const kLocalOrderRetainDays = 14;

bool isSqliteBusyError(Object error) {
  final text = '$error'.toLowerCase();
  return text.contains('database is locked') ||
      text.contains('sqliteexception(5)') ||
      text.contains('sqlite_busy');
}

class LocalDb {
  LocalDb({AppDatabase? database}) : db = database ?? AppDatabase();

  final AppDatabase db;

  /// Serialize writers so catch-up, WS, and screen refreshes do not open
  /// overlapping Drift transactions against the same SQLite file.
  Future<void> _writeChain = Future<void>.value();

  Future<T> _serializedWrite<T>(Future<T> Function() action) {
    final gate = Completer<T>();
    // catchError keeps the chain alive after a failed write; otherwise every
    // later writer hangs and sync looks "offline".
    _writeChain = _writeChain.catchError((_) {}).then((_) async {
      try {
        final value = await action();
        if (!gate.isCompleted) gate.complete(value);
      } catch (e, st) {
        if (!gate.isCompleted) gate.completeError(e, st);
      }
    }).catchError((_) {});
    return gate.future;
  }

  Future<T> _withBusyRetry<T>(Future<T> Function() action, {int attempts = 4}) async {
    Object? last;
    for (var i = 0; i < attempts; i++) {
      try {
        return await action();
      } catch (e) {
        last = e;
        if (!isSqliteBusyError(e) || i == attempts - 1) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 80 * (i + 1) * (i + 1)));
      }
    }
    // Unreachable — loop either returns or rethrows.
    throw last ?? StateError('write failed');
  }

  Future<void> close() => db.close();

  Stream<List<models.Product>> watchProducts() {
    return (db.select(db.products)
          ..where((t) => t.deleted.equals(0))
          // Name order stays stable when toggling availability (updated_at changes).
          ..orderBy([
            (t) => OrderingTerm.asc(t.category),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .watch()
        .map((rows) => rows.map(_mapProduct).toList());
  }

  Future<List<models.Product>> listProducts() async {
    final rows = await (db.select(db.products)
          ..where((t) => t.deleted.equals(0))
          ..orderBy([
            (t) => OrderingTerm.asc(t.category),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .get();
    return rows.map(_mapProduct).toList();
  }

  /// Live orders for UI: last [kLocalOrderRetainDays] days, plus any still-open
  /// bills / kitchen tickets older than that window.
  Stream<List<models.Order>> watchOrders() {
    final cutoff = DateTime.now()
        .toUtc()
        .subtract(const Duration(days: kLocalOrderRetainDays))
        .toIso8601String();
    return (db.select(db.orders)
          ..where(
            (t) =>
                t.createdAt.isBiggerOrEqualValue(cutoff) |
                (t.status.equals('placed') & t.paymentStatus.equals('unpaid')) |
                (t.status.equals('placed') &
                    t.kitchenStatus.isIn(const ['queued', 'preparing', 'ready'])),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .watch()
        .asyncMap(_hydrateOrders);
  }

  Stream<int> watchPendingCount() {
    return db
        .customSelect(
          "SELECT COUNT(*) AS c FROM outbox WHERE status = 'pending'",
          readsFrom: {db.outbox},
        )
        .watch()
        .map((rows) => rows.first.read<int>('c'));
  }

  Stream<int> watchFailedCount() {
    return db
        .customSelect(
          "SELECT COUNT(*) AS c FROM outbox WHERE status = 'failed'",
          readsFrom: {db.outbox},
        )
        .watch()
        .map((rows) => rows.first.read<int>('c'));
  }

  Future<List<OutboxData>> pendingOutbox({int limit = 40}) {
    return (db.select(db.outbox)
          ..where((t) => t.status.equals('pending'))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)])
          ..limit(limit))
        .get();
  }

  /// Drop successfully synced outbox rows so the table does not grow forever.
  Future<int> pruneSyncedOutbox() {
    return (db.delete(db.outbox)..where((t) => t.status.equals('synced'))).go();
  }

  /// Remove closed orders older than the retain window (keeps unpaid / open kitchen).
  Future<int> pruneStaleOrders({int retainDays = kLocalOrderRetainDays}) async {
    final cutoff = DateTime.now()
        .toUtc()
        .subtract(Duration(days: retainDays))
        .toIso8601String();
    final rows = await (db.select(db.orders)
          ..where((t) => t.createdAt.isSmallerThanValue(cutoff)))
        .get();
    var removed = 0;
    for (final row in rows) {
      final openBill = row.status != 'cancelled' && row.paymentStatus == 'unpaid';
      final openKitchen = row.status != 'cancelled' &&
          (row.kitchenStatus == 'queued' ||
              row.kitchenStatus == 'preparing' ||
              row.kitchenStatus == 'ready');
      if (openBill || openKitchen) continue;
      await deleteOrderLocally(row.id);
      removed++;
    }
    return removed;
  }

  /// Pending + permanently failed rows — keep these order IDs out of ghost purge.
  Future<List<OutboxData>> unsyncedOutbox() {
    return (db.select(db.outbox)
          ..where((t) => t.status.isIn(['pending', 'failed']))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
  }

  Future<void> markOutboxSynced(String id) {
    return (db.update(db.outbox)..where((t) => t.id.equals(id))).write(
      const OutboxCompanion(status: Value('synced')),
    );
  }

  Future<void> markOutboxAttempt(String id, {required bool failedPermanently}) async {
    final row = await (db.select(db.outbox)..where((t) => t.id.equals(id))).getSingle();
    await (db.update(db.outbox)..where((t) => t.id.equals(id))).write(
      OutboxCompanion(
        retryCount: Value(row.retryCount + 1),
        status: Value(failedPermanently ? 'failed' : 'pending'),
      ),
    );
  }

  Future<void> retryFailed() {
    return (db.update(db.outbox)..where((t) => t.status.equals('failed'))).write(
      const OutboxCompanion(status: Value('pending'), retryCount: Value(0)),
    );
  }

  Future<void> upsertProduct(models.Product product) {
    return db.into(db.products).insertOnConflictUpdate(
          ProductsCompanion(
            id: Value(product.id),
            name: Value(product.name),
            priceCents: Value(product.priceCents),
            stockQty: Value(product.stockQty),
            category: Value(product.category),
            description: Value(product.description),
            imageUrl: Value(product.imageUrl),
            available: Value(product.available ? 1 : 0),
            trackQty: Value(product.trackQty ? 1 : 0),
            variants: Value(product.variants.isEmpty ? null : jsonEncode(product.variants.map((v) => v.toJson()).toList())),
            deleted: const Value(0),
            updatedAt: Value(product.updatedAt),
          ),
        );
  }

  Future<void> replaceCatalog(List<models.Product> products) {
    return _serializedWrite(
      () => _withBusyRetry(() async {
        await db.transaction(() async {
          final keep = {for (final product in products) product.id};
          final existing = await db.select(db.products).get();
          for (final row in existing) {
            if (!keep.contains(row.id) && row.deleted == 0) {
              await (db.update(db.products)..where((t) => t.id.equals(row.id))).write(
                const ProductsCompanion(deleted: Value(1), available: Value(0)),
              );
            }
          }
          for (final product in products) {
            await upsertProduct(product);
          }
        });
      }),
    );
  }

  Future<void> deleteProduct(String productId) {
    return (db.update(db.products)..where((t) => t.id.equals(productId))).write(
      ProductsCompanion(
        deleted: const Value(1),
        available: const Value(0),
        updatedAt: Value(DateTime.now().toUtc().toIso8601String()),
      ),
    );
  }

  Future<void> updateStockQty(String productId, int newQty) {
    return (db.update(db.products)..where((t) => t.id.equals(productId))).write(
      ProductsCompanion(
        stockQty: Value(newQty),
        updatedAt: Value(DateTime.now().toUtc().toIso8601String()),
      ),
    );
  }

  Future<void> replaceUsers(List<models.StaffUser> staff) async {
    await db.transaction(() async {
      for (final user in staff) {
        await db.into(db.users).insertOnConflictUpdate(
              UsersCompanion(
                id: Value(user.id),
                name: Value(user.name),
                pinHash: Value(user.pinHash),
                role: Value(user.role.name),
                active: Value(user.active ? 1 : 0),
                createdAt: Value(user.createdAt),
                updatedAt: Value(user.updatedAt),
              ),
            );
      }
    });
  }

  Stream<List<models.MenuCategory>> watchCategories() {
    return (db.select(db.categories)..orderBy([
          (t) => OrderingTerm.asc(t.sortOrder),
          (t) => OrderingTerm.asc(t.name),
        ]))
        .watch()
        .map((rows) => rows.map(_mapCategory).toList());
  }

  Future<void> replaceCategories(List<models.MenuCategory> items) async {
    await db.transaction(() async {
      await db.delete(db.categories).go();
      for (final item in items) {
        await db.into(db.categories).insertOnConflictUpdate(
              CategoriesCompanion(
                id: Value(item.id),
                name: Value(item.name),
                sortOrder: Value(item.sortOrder),
                station: Value(item.station),
              ),
            );
      }
    });
  }

  Stream<List<models.Ingredient>> watchIngredients() {
    return (db.select(db.ingredients)
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .watch()
        .map((rows) => rows.map(_mapIngredient).toList());
  }

  Future<List<models.Ingredient>> listIngredients() async {
    final rows = await (db.select(db.ingredients)..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
    return rows.map(_mapIngredient).toList();
  }

  Future<void> upsertIngredient(models.Ingredient ingredient) async {
    await db.into(db.ingredients).insertOnConflictUpdate(
          IngredientsCompanion(
            id: Value(ingredient.id),
            name: Value(ingredient.name),
            unit: Value(ingredient.unit.apiName),
            stockQty: Value(ingredient.stockQty),
            lowStockQty: Value(ingredient.lowStockQty),
            active: Value(ingredient.active ? 1 : 0),
            updatedAt: Value(ingredient.updatedAt),
          ),
        );
  }

  Future<void> replaceIngredients(List<models.Ingredient> items) async {
    await db.transaction(() async {
      await db.delete(db.ingredients).go();
      for (final item in items) {
        await upsertIngredient(item);
      }
    });
  }

  Future<void> updateIngredientQty(String id, double newQty) async {
    await (db.update(db.ingredients)..where((t) => t.id.equals(id))).write(
      IngredientsCompanion(
        stockQty: Value(newQty),
        updatedAt: Value(DateTime.now().toUtc().toIso8601String()),
      ),
    );
  }

  Future<List<models.Recipe>> listRecipes() async {
    final rows = await db.select(db.recipes).get();
    final result = <models.Recipe>[];
    for (final row in rows) {
      result.add(await _recipeWithLines(row));
    }
    return result;
  }

  Stream<List<models.Recipe>> watchRecipes() {
    return (db.select(db.recipes)).watch().asyncMap((rows) async {
      final result = <models.Recipe>[];
      for (final row in rows) {
        result.add(await _recipeWithLines(row));
      }
      return result;
    });
  }

  Future<List<models.Recipe>> listRecipesForProduct(String productId) async {
    final rows = await (db.select(db.recipes)..where((t) => t.productId.equals(productId))).get();
    final result = <models.Recipe>[];
    for (final row in rows) {
      result.add(await _recipeWithLines(row));
    }
    return result;
  }

  Future<void> replaceRecipes(List<models.Recipe> items) async {
    await db.transaction(() async {
      await db.delete(db.recipeLines).go();
      await db.delete(db.recipes).go();
      for (final recipe in items) {
        await _upsertRecipe(recipe);
      }
    });
  }

  Future<void> replaceRecipesForProduct(String productId, List<models.Recipe> items) async {
    await db.transaction(() async {
      final existing = await (db.select(db.recipes)..where((t) => t.productId.equals(productId))).get();
      for (final r in existing) {
        await (db.delete(db.recipeLines)..where((t) => t.recipeId.equals(r.id))).go();
      }
      await (db.delete(db.recipes)..where((t) => t.productId.equals(productId))).go();
      for (final recipe in items) {
        await _upsertRecipe(recipe);
      }
    });
  }

  Future<void> _upsertRecipe(models.Recipe recipe) async {
    await db.into(db.recipes).insertOnConflictUpdate(
          RecipesCompanion(
            id: Value(recipe.id),
            productId: Value(recipe.productId),
            variantId: Value(recipe.variantId),
            updatedAt: Value(recipe.updatedAt.isEmpty
                ? DateTime.now().toUtc().toIso8601String()
                : recipe.updatedAt),
          ),
        );
    for (final line in recipe.lines) {
      await db.into(db.recipeLines).insertOnConflictUpdate(
            RecipeLinesCompanion(
              id: Value(line.id.isEmpty ? _uuid.v4() : line.id),
              recipeId: Value(recipe.id),
              ingredientId: Value(line.ingredientId),
              qty: Value(line.qty),
            ),
          );
    }
  }

  Future<models.Recipe> _recipeWithLines(Recipe row) async {
    final lines = await (db.select(db.recipeLines)..where((t) => t.recipeId.equals(row.id))).get();
    final mapped = <models.RecipeLine>[];
    for (final line in lines) {
      final ing = await (db.select(db.ingredients)..where((t) => t.id.equals(line.ingredientId))).getSingleOrNull();
      mapped.add(
        models.RecipeLine(
          id: line.id,
          recipeId: line.recipeId,
          ingredientId: line.ingredientId,
          qty: line.qty,
          ingredientName: ing?.name,
          ingredientUnit: ing == null ? null : models.IngredientUnitX.fromName(ing.unit),
        ),
      );
    }
    return models.Recipe(
      id: row.id,
      productId: row.productId,
      variantId: row.variantId,
      updatedAt: row.updatedAt,
      lines: mapped,
    );
  }

  models.Ingredient _mapIngredient(Ingredient row) {
    return models.Ingredient(
      id: row.id,
      name: row.name,
      unit: models.IngredientUnitX.fromName(row.unit),
      stockQty: row.stockQty,
      lowStockQty: row.lowStockQty,
      active: row.active != 0,
      updatedAt: row.updatedAt,
    );
  }

  Future<models.Recipe?> _resolveRecipeForSale(String productId, String? variantName) async {
    final all = await listRecipesForProduct(productId);
    if (all.isEmpty) return null;
    if (variantName != null && variantName.trim().isNotEmpty) {
      final product = await (db.select(db.products)..where((t) => t.id.equals(productId))).getSingleOrNull();
      if (product != null) {
        final variants = _mapProduct(product).variants;
        for (final v in variants) {
          if (v.name == variantName.trim()) {
            for (final r in all) {
              if (r.variantId == v.id && r.lines.isNotEmpty) return r;
            }
          }
        }
      }
    }
    for (final r in all) {
      if ((r.variantId == null || r.variantId!.isEmpty) && r.lines.isNotEmpty) return r;
    }
    return null;
  }

  models.MenuCategory _mapCategory(Category row) {
    return models.MenuCategory(
      id: row.id,
      name: row.name,
      sortOrder: row.sortOrder,
      station: row.station,
    );
  }

  Future<List<models.StaffUser>> listUsers() async {
    final rows = await (db.select(db.users)..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
    return rows.map(_mapUser).toList();
  }

  Future<models.StaffUser?> findUserByName(String name) async {
    final row = await (db.select(db.users)..where((t) => t.name.lower().equals(name.toLowerCase()))).getSingleOrNull();
    return row == null ? null : _mapUser(row);
  }

  Future<models.Order?> getOrder(String id) async {
    final row = await (db.select(db.orders)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    return _orderWithItems(row);
  }

  Future<void> upsertOrderFromHost(models.Order order) {
    return _serializedWrite(
      () => _withBusyRetry(() async {
        await db.transaction(() async {
          // Host orders can arrive (WS / catch-up) before the catalog row exists
          // locally. Satisfy order_items.product_id FK with a stub; later catalog
          // sync overwrites with the real product.
          await _ensureProductsForHostOrderItems(order.items);

          await db.into(db.orders).insertOnConflictUpdate(
                OrdersCompanion(
                  id: Value(order.id),
                  placedByUserId: Value(order.placedByUserId),
                  tableNumber: Value(order.tableNumber),
                  tableId: Value(order.tableId),
                  status: Value(order.status),
                  totalCents: Value(order.totalCents),
                  serviceChargeCents: Value(order.serviceChargeCents),
                  note: Value(order.note),
                  createdAt: Value(order.createdAt),
                  cancelledAt: Value(order.cancelledAt),
                  cancelledByUserId: Value(order.cancelledByUserId),
                  syncedAt: Value(order.syncedAt),
                  printedAt: Value(order.printedAt),
                  source: Value(order.source.name),
                  orderType: Value(order.orderType.apiName),
                  paymentStatus: Value(order.paymentStatus.apiName),
                  paidAt: Value(order.paidAt),
                  displayNo: Value(order.displayNo),
                  kitchenStatus: Value(order.kitchenStatus.apiName),
                  kitchenStartedAt: Value(order.kitchenStartedAt),
                  kitchenReadyAt: Value(order.kitchenReadyAt),
                  kitchenServedAt: Value(order.kitchenServedAt),
                ),
              );
          // Replace items fully — edit/sync can change line ids, so upsert alone duplicates.
          await (db.delete(db.orderItems)..where((t) => t.orderId.equals(order.id))).go();
          for (final item in order.items) {
            await db.into(db.orderItems).insert(
                  OrderItemsCompanion(
                    id: Value(item.id),
                    orderId: Value(item.orderId),
                    productId: Value(item.productId),
                    qty: Value(item.qty),
                    unitPriceCents: Value(item.unitPriceCents),
                    variantName: Value(item.variantName),
                  ),
                );
          }
        });
      }),
    );
  }

  /// Bulk host catch-up: chunked transactions with yields so UI/health keep running.
  Future<void> upsertOrdersFromHost(List<models.Order> orders, {int chunkSize = 25}) async {
    if (orders.isEmpty) return;
    for (var i = 0; i < orders.length; i += chunkSize) {
      final chunk = orders.sublist(
        i,
        i + chunkSize > orders.length ? orders.length : i + chunkSize,
      );
      await _serializedWrite(
        () => _withBusyRetry(() async {
          await db.transaction(() async {
            for (final order in chunk) {
              await _ensureProductsForHostOrderItems(order.items);
              await db.into(db.orders).insertOnConflictUpdate(
                    OrdersCompanion(
                      id: Value(order.id),
                      placedByUserId: Value(order.placedByUserId),
                      tableNumber: Value(order.tableNumber),
                      tableId: Value(order.tableId),
                      status: Value(order.status),
                      totalCents: Value(order.totalCents),
                      serviceChargeCents: Value(order.serviceChargeCents),
                      note: Value(order.note),
                      createdAt: Value(order.createdAt),
                      cancelledAt: Value(order.cancelledAt),
                      cancelledByUserId: Value(order.cancelledByUserId),
                      syncedAt: Value(order.syncedAt),
                      printedAt: Value(order.printedAt),
                      source: Value(order.source.name),
                      orderType: Value(order.orderType.apiName),
                      paymentStatus: Value(order.paymentStatus.apiName),
                      paidAt: Value(order.paidAt),
                      displayNo: Value(order.displayNo),
                      kitchenStatus: Value(order.kitchenStatus.apiName),
                      kitchenStartedAt: Value(order.kitchenStartedAt),
                      kitchenReadyAt: Value(order.kitchenReadyAt),
                      kitchenServedAt: Value(order.kitchenServedAt),
                    ),
                  );
              await (db.delete(db.orderItems)..where((t) => t.orderId.equals(order.id))).go();
              for (final item in order.items) {
                await db.into(db.orderItems).insert(
                      OrderItemsCompanion(
                        id: Value(item.id),
                        orderId: Value(item.orderId),
                        productId: Value(item.productId),
                        qty: Value(item.qty),
                        unitPriceCents: Value(item.unitPriceCents),
                        variantName: Value(item.variantName),
                      ),
                    );
              }
            }
          });
        }),
      );
      // Let health / WS / UI frames run between chunks during large catch-ups.
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Insert placeholder products for any line item whose id is missing locally.
  /// Does not overwrite an existing catalog row (including soft-deleted ones —
  /// those still satisfy the FK).
  Future<void> _ensureProductsForHostOrderItems(List<models.OrderItem> items) async {
    final seen = <String>{};
    final now = DateTime.now().toUtc().toIso8601String();
    for (final item in items) {
      final id = item.productId.trim();
      if (id.isEmpty || !seen.add(id)) continue;
      final existing = await (db.select(db.products)..where((t) => t.id.equals(id))).getSingleOrNull();
      if (existing != null) continue;
      final name = (item.productName ?? '').trim();
      await db.into(db.products).insert(
            ProductsCompanion(
              id: Value(id),
              name: Value(name.isEmpty ? 'Unknown item' : name),
              priceCents: Value(item.unitPriceCents < 0 ? 0 : item.unitPriceCents),
              stockQty: const Value(0),
              category: const Value(null),
              description: const Value(null),
              imageUrl: const Value(null),
              available: const Value(0),
              trackQty: const Value(0),
              variants: const Value(null),
              deleted: const Value(0),
              updatedAt: Value(now),
            ),
          );
    }
  }

  Future<void> markOrderCancelled(models.Order order) {
    return upsertOrderFromHost(order);
  }

  /// Reverses local sale stock deductions for an order that never reached the host.
  Future<void> restockOrder(String orderId) async {
    final movements = await (db.select(db.stockMovements)
          ..where((t) => t.orderId.equals(orderId) & t.delta.isSmallerThanValue(0)))
        .get();
    if (movements.isEmpty) return;
    final byProduct = <String, int>{};
    for (final m in movements) {
      byProduct[m.productId] = (byProduct[m.productId] ?? 0) + (-m.delta);
    }
    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction(() async {
      for (final entry in byProduct.entries) {
        final product =
            await (db.select(db.products)..where((t) => t.id.equals(entry.key))).getSingleOrNull();
        if (product == null || product.trackQty == 0) continue;
        await (db.update(db.products)..where((t) => t.id.equals(entry.key))).write(
          ProductsCompanion(
            stockQty: Value(product.stockQty + entry.value),
            updatedAt: Value(now),
          ),
        );
        await db.into(db.stockMovements).insert(
              StockMovementsCompanion(
                id: Value(_uuid.v4()),
                productId: Value(entry.key),
                delta: Value(entry.value),
                reason: const Value('sync_fail_restock'),
                orderId: Value(orderId),
                createdAt: Value(now),
              ),
            );
      }
      // Drop original sale rows so a second restock/delete cannot double-apply.
      await (db.delete(db.stockMovements)
            ..where((t) => t.orderId.equals(orderId) & t.delta.isSmallerThanValue(0)))
          .go();
    });
  }

  Future<void> deleteOrderLocally(String orderId) async {
    await restockOrder(orderId);
    await db.transaction(() async {
      await (db.delete(db.orderItems)..where((t) => t.orderId.equals(orderId))).go();
      await (db.delete(db.stockMovements)..where((t) => t.orderId.equals(orderId))).go();
      await (db.delete(db.orders)..where((t) => t.id.equals(orderId))).go();
    });
  }

  /// Removes local orders for [dayYmd] that are not on the host and not pending sync.
  Future<int> purgeGhostOrdersForDay({
    required String dayYmd,
    required Set<String> hostOrderIds,
    required Set<String> keepIds,
  }) async {
    // Narrow scan around the local calendar day (±1 day for TZ offsets).
    final day = DateTime.parse(dayYmd);
    final rows = await (db.select(db.orders)
          ..where(
            (t) =>
                t.createdAt.isBiggerOrEqualValue(
                      day.toUtc().subtract(const Duration(days: 1)).toIso8601String(),
                    ) &
                t.createdAt.isSmallerThanValue(
                  day.toUtc().add(const Duration(days: 2)).toIso8601String(),
                ),
          ))
        .get();
    var removed = 0;
    for (final row in rows) {
      final created = DateTime.tryParse(row.createdAt)?.toLocal();
      if (created == null) continue;
      final ymd =
          '${created.year.toString().padLeft(4, '0')}-${created.month.toString().padLeft(2, '0')}-${created.day.toString().padLeft(2, '0')}';
      if (ymd != dayYmd) continue;
      if (hostOrderIds.contains(row.id) || keepIds.contains(row.id)) continue;
      await deleteOrderLocally(row.id);
      removed++;
    }
    return removed;
  }

  Future<String> submitOrder({
    required String userId,
    required List<models.CartLine> lines,
    String? tableNumber,
    String? tableId,
    String? customerName,
    int taxBps = 0,
    int serviceChargeCents = 0,
    models.OrderSource source = models.OrderSource.tablet,
    models.OrderType orderType = models.OrderType.dineIn,
  }) async {
    if (lines.isEmpty) {
      throw StateError('Cart is empty');
    }

    final now = DateTime.now().toUtc().toIso8601String();
    final orderId = _uuid.v4();
    final items = <models.OrderItem>[];
    var subtotal = 0;

    for (final line in lines) {
      items.add(
        models.OrderItem(
          id: _uuid.v4(),
          orderId: orderId,
          productId: line.product.id,
          qty: line.qty,
          unitPriceCents: line.unitPriceCents,
          productName: line.product.name,
          variantName: line.variant?.name,
        ),
      );
      subtotal += line.lineTotalCents;
    }

    final tax = (subtotal * taxBps / 10000).round();
    // Service/delivery charges are applied later at the order booth.
    final service = 0;
    final total = subtotal + tax + service;
    final note = (customerName == null || customerName.trim().isEmpty) ? null : customerName.trim();

    final orderPayload = {
      'id': orderId,
      'placed_by_user_id': userId,
      'table_number': tableNumber?.trim().isEmpty == true ? null : tableNumber?.trim(),
      'table_id': tableId,
      'note': note,
      'status': 'placed',
      'total_cents': total,
      'service_charge_cents': service,
      'created_at': now,
      'source': source.name,
      'order_type': orderType.apiName,
      'items': items.map((i) => i.toJson()).toList(),
    };

    await db.transaction(() async {
      await db.into(db.orders).insert(
            OrdersCompanion(
              id: Value(orderId),
              placedByUserId: Value(userId),
              tableNumber: Value(tableNumber),
              tableId: Value(tableId),
              status: const Value('placed'),
              totalCents: Value(total),
              serviceChargeCents: Value(service),
              note: Value(note),
              createdAt: Value(now),
              source: Value(source.name),
              orderType: Value(orderType.apiName),
            ),
          );

      for (final item in items) {
        await db.into(db.orderItems).insert(
              OrderItemsCompanion(
                id: Value(item.id),
                orderId: Value(item.orderId),
                productId: Value(item.productId),
                qty: Value(item.qty),
                unitPriceCents: Value(item.unitPriceCents),
                variantName: Value(item.variantName),
              ),
            );

        final recipe = await _resolveRecipeForSale(item.productId, item.variantName);
        if (recipe != null && recipe.lines.isNotEmpty) {
          for (final line in recipe.lines) {
            final ing = await (db.select(db.ingredients)..where((t) => t.id.equals(line.ingredientId))).getSingleOrNull();
            if (ing == null) continue;
            final next = ing.stockQty - (line.qty * item.qty);
            await (db.update(db.ingredients)..where((t) => t.id.equals(line.ingredientId))).write(
              IngredientsCompanion(
                stockQty: Value(next < 0 ? 0 : next),
                updatedAt: Value(now),
              ),
            );
          }
        } else {
          final product = await (db.select(db.products)..where((t) => t.id.equals(item.productId))).getSingle();
          if (product.trackQty != 0) {
            final next = product.stockQty - item.qty;
            await (db.update(db.products)..where((t) => t.id.equals(item.productId))).write(
              ProductsCompanion(
                stockQty: Value(next < 0 ? 0 : next),
                updatedAt: Value(now),
              ),
            );

            await db.into(db.stockMovements).insert(
                  StockMovementsCompanion(
                    id: Value(_uuid.v4()),
                    productId: Value(item.productId),
                    delta: Value(-item.qty),
                    reason: const Value('sale'),
                    orderId: Value(orderId),
                    createdAt: Value(now),
                  ),
                );
          }
        }
      }

      await insertToOutbox(
        id: orderId,
        entityType: 'order',
        payload: orderPayload,
        alreadyInTransaction: true,
      );
    });

    return orderId;
  }

  Future<void> insertToOutbox({
    required String id,
    required String entityType,
    required Map<String, dynamic> payload,
    bool alreadyInTransaction = false,
  }) async {
    Future<void> write() async {
      await db.into(db.outbox).insertOnConflictUpdate(
            OutboxCompanion(
              id: Value(id),
              entityType: Value(entityType),
              payload: Value(jsonEncode(payload)),
              status: const Value('pending'),
              retryCount: const Value(0),
              createdAt: Value(DateTime.now().toUtc().toIso8601String()),
            ),
          );
    }

    if (alreadyInTransaction) {
      await write();
    } else {
      await db.transaction(write);
    }
  }

  Future<models.Order> _orderWithItems(Order row) async {
    final list = await _hydrateOrders([row]);
    return list.first;
  }

  /// Batch-load items, product names, and placers for [rows] (avoids N+1).
  Future<List<models.Order>> _hydrateOrders(List<Order> rows) async {
    if (rows.isEmpty) return const [];

    final orderIds = rows.map((r) => r.id).toList(growable: false);
    final allItems = await (db.select(db.orderItems)
          ..where((t) => t.orderId.isIn(orderIds)))
        .get();

    final productIds = allItems.map((i) => i.productId).toSet().toList();
    final userIds = rows.map((r) => r.placedByUserId).toSet().toList();

    final products = productIds.isEmpty
        ? const <Product>[]
        : await (db.select(db.products)..where((t) => t.id.isIn(productIds))).get();
    final staff = userIds.isEmpty
        ? const <User>[]
        : await (db.select(db.users)..where((t) => t.id.isIn(userIds))).get();

    final productNames = {for (final p in products) p.id: p.name};
    final userNames = {for (final u in staff) u.id: u.name};
    final itemsByOrder = <String, List<OrderItem>>{};
    for (final item in allItems) {
      (itemsByOrder[item.orderId] ??= <OrderItem>[]).add(item);
    }

    return [
      for (final row in rows)
        models.Order(
          id: row.id,
          placedByUserId: row.placedByUserId,
          tableNumber: row.tableNumber,
          tableId: row.tableId,
          status: row.status,
          totalCents: row.totalCents,
          serviceChargeCents: row.serviceChargeCents,
          note: row.note,
          createdAt: row.createdAt,
          cancelledAt: row.cancelledAt,
          cancelledByUserId: row.cancelledByUserId,
          syncedAt: row.syncedAt,
          printedAt: row.printedAt,
          placedByName: userNames[row.placedByUserId],
          items: [
            for (final item in itemsByOrder[row.id] ?? const <OrderItem>[])
              models.OrderItem(
                id: item.id,
                orderId: item.orderId,
                productId: item.productId,
                qty: item.qty,
                unitPriceCents: item.unitPriceCents,
                productName: productNames[item.productId],
                variantName: item.variantName,
              ),
          ],
          source: models.OrderSource.fromName(row.source),
          orderType: models.OrderType.fromName(row.orderType),
          paymentStatus: models.PaymentStatus.fromName(row.paymentStatus),
          paidAt: row.paidAt,
          displayNo: row.displayNo,
          kitchenStatus: models.KitchenStatus.fromName(row.kitchenStatus),
          kitchenStartedAt: row.kitchenStartedAt,
          kitchenReadyAt: row.kitchenReadyAt,
          kitchenServedAt: row.kitchenServedAt,
        ),
    ];
  }

  models.Product _mapProduct(Product row) {
    return models.Product(
      id: row.id,
      name: row.name,
      priceCents: row.priceCents,
      stockQty: row.stockQty,
      category: row.category,
      description: row.description,
      imageUrl: row.imageUrl,
      available: row.available != 0,
      trackQty: row.trackQty != 0,
      variants: _parseVariants(row.variants),
      updatedAt: row.updatedAt,
    );
  }

  List<models.ProductVariant> _parseVariants(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .map((e) => models.ProductVariant.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  models.StaffUser _mapUser(User row) {
    return models.StaffUser(
      id: row.id,
      name: row.name,
      pinHash: row.pinHash,
      role: models.UserRole.fromName(row.role),
      active: row.active != 0,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }
}
