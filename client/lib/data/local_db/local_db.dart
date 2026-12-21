import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/business_day.dart';
import '../../domain/local_day.dart';
import '../../domain/models/models.dart' as models;
import 'app_database.dart';

const _uuid = Uuid();

class LocalDb {
  LocalDb({AppDatabase? database}) : db = database ?? AppDatabase();

  final AppDatabase db;

  Future<void> close() => db.close();

  Stream<List<models.Product>> watchProducts() {
    return (db.select(db.products)
          ..where((t) => t.deleted.equals(0))
          ..orderBy([
            (t) => OrderingTerm.asc(t.sortOrder),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .watch()
        .map((rows) => rows.map(_mapProduct).toList());
  }

  Future<List<models.Product>> listProducts() async {
    final rows = await (db.select(db.products)
          ..where((t) => t.deleted.equals(0))
          ..orderBy([
            (t) => OrderingTerm.asc(t.sortOrder),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .get();
    return rows.map(_mapProduct).toList();
  }

  Stream<List<models.Order>> watchOrders({bool todayOnly = false, String? businessDayStartedAt}) {
    return (db.select(db.orders)..orderBy([(t) => OrderingTerm.desc(t.createdAt)])).watch().asyncMap((rows) async {
      final keepIds = todayOnly ? await unsyncedOrderIds() : const <String>{};
      final startedAt = todayOnly ? (businessDayStartedAt ?? localDayStartIso()) : null;
      final today = todayOnly ? localDayYmd() : null;
      final filtered = <Order>[];
      for (final row in rows) {
        if (todayOnly && !keepIds.contains(row.id)) {
          final inWindow = businessDayStartedAt != null && businessDayStartedAt.isNotEmpty
              ? orderInBusinessWindow(row.createdAt, startedAt: startedAt)
              : orderCreatedOnLocalDay(row.createdAt, today!);
          if (!inWindow) continue;
        }
        filtered.add(row);
      }
      return _ordersWithItems(filtered);
    });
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

  Future<List<OutboxData>> pendingOutbox() {
    return (db.select(db.outbox)
          ..where((t) => t.status.equals('pending'))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
  }

  Future<Set<String>> unsyncedOrderIds() async {
    final rows = await unsyncedOutbox();
    final ids = <String>{};
    for (final row in rows) {
      if (row.entityType != 'order') continue;
      ids.add(row.id);
      try {
        final decoded = jsonDecode(row.payload);
        if (decoded is Map && decoded['id'] is String) {
          ids.add(decoded['id'] as String);
        }
      } catch (_) {}
    }
    return ids;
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
            sortOrder: Value(product.sortOrder),
            updatedAt: Value(product.updatedAt),
          ),
        );
  }

  Future<void> replaceCatalog(List<models.Product> products) async {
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
    return models.MenuCategory(id: row.id, name: row.name, sortOrder: row.sortOrder);
  }

  Future<List<models.StaffUser>> listUsers() async {
    final rows = await (db.select(db.users)..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
    return rows.map(_mapUser).toList();
  }

  Future<models.StaffUser?> findUserByName(String name) async {
    final row = await (db.select(db.users)..where((t) => t.name.lower().equals(name.toLowerCase()))).getSingleOrNull();
    return row == null ? null : _mapUser(row);
  }

  Future<void> upsertOrderFromHost(models.Order order) async {
    await db.transaction(() async {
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

  /// Drops a cached host order from this device. Does not restock — the host still owns stock.
  Future<void> deleteSyncedOrderCache(String orderId) async {
    await db.transaction(() async {
      await (db.delete(db.orderItems)..where((t) => t.orderId.equals(orderId))).go();
      await (db.delete(db.stockMovements)..where((t) => t.orderId.equals(orderId))).go();
      await (db.delete(db.orders)..where((t) => t.id.equals(orderId))).go();
      await (db.delete(db.outbox)
            ..where((t) => t.id.equals(orderId) & t.status.equals('synced')))
          .go();
    });
  }

  /// Tablets keep today plus any order still waiting to sync. Older synced history stays on the host.
  Future<int> pruneTabletOrdersToToday({String? todayYmd, String? businessDayStartedAt}) async {
    final today = todayYmd ?? localDayYmd();
    final startedAt = businessDayStartedAt;
    final keepIds = await unsyncedOrderIds();
    final rows = await db.select(db.orders).get();
    var removed = 0;
    for (final row in rows) {
      if (keepIds.contains(row.id)) continue;
      final keep = startedAt != null && startedAt.isNotEmpty
          ? orderInBusinessWindow(row.createdAt, startedAt: startedAt)
          : orderCreatedOnLocalDay(row.createdAt, today);
      if (keep) continue;
      await deleteSyncedOrderCache(row.id);
      removed++;
    }
    return removed;
  }

  /// Removes local orders for [dayYmd] that are not on the host and not pending sync.
  Future<int> purgeGhostOrdersForDay({
    required String dayYmd,
    required Set<String> hostOrderIds,
    required Set<String> keepIds,
    String? businessDayStartedAt,
  }) async {
    final rows = await db.select(db.orders).get();
    var removed = 0;
    for (final row in rows) {
      final inDay = businessDayStartedAt != null && businessDayStartedAt.isNotEmpty
          ? orderInBusinessWindow(row.createdAt, startedAt: businessDayStartedAt)
          : orderCreatedOnLocalDay(row.createdAt, dayYmd);
      if (!inDay) continue;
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

  Future<List<models.Order>> _ordersWithItems(List<Order> rows) async {
    if (rows.isEmpty) return const [];

    final itemRows = await db.select(db.orderItems).get();
    final productRows = await db.customSelect('SELECT id, name FROM products').get();
    final userRows = await db.customSelect('SELECT id, name FROM users').get();

    final productNames = <String, String>{
      for (final row in productRows) row.read<String>('id'): row.read<String>('name'),
    };
    final userNames = <String, String>{
      for (final row in userRows) row.read<String>('id'): row.read<String>('name'),
    };
    final itemsByOrder = <String, List<models.OrderItem>>{};
    for (final item in itemRows) {
      itemsByOrder.putIfAbsent(item.orderId, () => <models.OrderItem>[]).add(
            models.OrderItem(
              id: item.id,
              orderId: item.orderId,
              productId: item.productId,
              qty: item.qty,
              unitPriceCents: item.unitPriceCents,
              productName: productNames[item.productId],
              variantName: item.variantName,
            ),
          );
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
          items: itemsByOrder[row.id] ?? const [],
          source: models.OrderSource.fromName(row.source),
          orderType: models.OrderType.fromName(row.orderType),
          paymentStatus: models.PaymentStatus.fromName(row.paymentStatus),
          paidAt: row.paidAt,
          displayNo: row.displayNo,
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
      sortOrder: row.sortOrder,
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
