import 'package:flutter_test/flutter_test.dart';
import 'package:tillsync_client/domain/models/models.dart';
import 'package:tillsync_client/domain/stock_availability.dart';

Product product({
  required String id,
  int stockQty = 5,
  bool trackQty = true,
  List<ProductVariant> variants = const [],
}) {
  return Product(
    id: id,
    name: 'Item $id',
    priceCents: 500,
    stockQty: stockQty,
    trackQty: trackQty,
    variants: variants,
    updatedAt: '2026-01-01T00:00:00.000Z',
  );
}

Ingredient ingredient({
  required String id,
  double stockQty = 100,
  bool active = true,
}) {
  return Ingredient(
    id: id,
    name: 'Ing $id',
    unit: IngredientUnit.g,
    stockQty: stockQty,
    active: active,
    updatedAt: '2026-01-01T00:00:00.000Z',
  );
}

Recipe recipe({
  required String productId,
  String? variantId,
  required List<RecipeLine> lines,
}) {
  return Recipe(
    id: 'r-$productId-${variantId ?? 'base'}',
    productId: productId,
    variantId: variantId,
    lines: lines,
  );
}

void main() {
  group('estimatedServings / shortfalls', () {
    test('estimates servings from limiting ingredient', () {
      final r = recipe(
        productId: 'burger',
        lines: const [
          RecipeLine(id: 'l1', recipeId: 'r', ingredientId: 'flour', qty: 50),
          RecipeLine(id: 'l2', recipeId: 'r', ingredientId: 'oil', qty: 10),
        ],
      );
      final flour = ingredient(id: 'flour', stockQty: 120);
      final oil = ingredient(id: 'oil', stockQty: 100);
      expect(estimatedServings(recipe: r, ingredients: [flour, oil]), 2);
    });

    test('cartStockShortfalls lists tracked out-of-stock lines', () {
      final drink = product(id: 'drink', stockQty: 0, trackQty: true);
      final free = product(id: 'free', stockQty: 0, trackQty: false);
      final short = cartStockShortfalls(
        lines: [
          (product: drink, variant: null, qty: 1),
          (product: free, variant: null, qty: 1),
        ],
        recipes: const [],
        ingredients: const [],
      );
      expect(short, ['Item drink']);
    });
  });

  group('productIsInStock', () {
    test('tracked product with stock > 0 is sellable', () {
      expect(
        productIsInStock(
          product: product(id: 'p1', stockQty: 2),
          recipes: const [],
          ingredients: const [],
        ),
        isTrue,
      );
    });

    test('tracked product with zero stock is not sellable', () {
      expect(
        productIsInStock(
          product: product(id: 'p1', stockQty: 0),
          recipes: const [],
          ingredients: const [],
        ),
        isFalse,
      );
    });

    test('untracked product is always sellable', () {
      expect(
        productIsInStock(
          product: product(id: 'p1', stockQty: 0, trackQty: false),
          recipes: const [],
          ingredients: const [],
        ),
        isTrue,
      );
    });

    test('recipe product needs enough ingredients', () {
      final p = product(id: 'burger');
      final flour = ingredient(id: 'flour', stockQty: 80);
      final r = recipe(
        productId: 'burger',
        lines: const [
          RecipeLine(id: 'l1', recipeId: 'r', ingredientId: 'flour', qty: 50),
        ],
      );

      expect(
        productIsInStock(product: p, recipes: [r], ingredients: [flour]),
        isTrue,
      );
      expect(
        productIsInStock(
          product: p,
          recipes: [r],
          ingredients: [flour.copyWith(stockQty: 40)],
        ),
        isFalse,
      );
    });

    test('inactive ingredient blocks recipe availability', () {
      final p = product(id: 'burger');
      final bun = ingredient(id: 'bun', stockQty: 10, active: false);
      final r = recipe(
        productId: 'burger',
        lines: const [
          RecipeLine(id: 'l1', recipeId: 'r', ingredientId: 'bun', qty: 1),
        ],
      );
      expect(
        productIsInStock(product: p, recipes: [r], ingredients: [bun]),
        isFalse,
      );
    });

    test('variant recipe is checked when a variant is selected', () {
      const large = ProductVariant(id: 'v-large', name: 'Large', priceCents: 800);
      final p = product(id: 'pizza', variants: const [large]);
      final dough = ingredient(id: 'dough', stockQty: 100);
      final rLarge = recipe(
        productId: 'pizza',
        variantId: 'v-large',
        lines: const [
          RecipeLine(id: 'l1', recipeId: 'r', ingredientId: 'dough', qty: 200),
        ],
      );

      expect(
        productIsInStock(
          product: p,
          recipes: [rLarge],
          ingredients: [dough],
          variant: large,
        ),
        isFalse,
      );
      expect(
        productIsInStock(
          product: p,
          recipes: [rLarge],
          ingredients: [dough.copyWith(stockQty: 250)],
          variant: large,
        ),
        isTrue,
      );
    });
  });

  group('recipeCanMake', () {
    test('scales ingredient need by qty', () {
      final r = recipe(
        productId: 'p',
        lines: const [
          RecipeLine(id: 'l1', recipeId: 'r', ingredientId: 'a', qty: 10),
        ],
      );
      final a = ingredient(id: 'a', stockQty: 25);
      expect(recipeCanMake(recipe: r, ingredients: [a], qty: 2), isTrue);
      expect(recipeCanMake(recipe: r, ingredients: [a], qty: 3), isFalse);
    });
  });
}
