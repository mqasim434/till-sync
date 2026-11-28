import 'package:flutter_test/flutter_test.dart';
import 'package:tillsync_client/domain/ingredient_qty.dart';
import 'package:tillsync_client/domain/models/models.dart';

void main() {
  group('display ↔ base conversion', () {
    test('kg/L multiply and divide by 1000', () {
      expect(ingredientBaseFromDisplay(1.5, IngredientUnit.g), 1500);
      expect(ingredientDisplayFromBase(1500, IngredientUnit.g), 1.5);
      expect(ingredientBaseFromDisplay(2, IngredientUnit.ml), 2000);
      expect(ingredientDisplayFromBase(2000, IngredientUnit.ml), 2);
    });

    test('pieces are 1:1', () {
      expect(ingredientBaseFromDisplay(12, IngredientUnit.pcs), 12);
      expect(ingredientDisplayFromBase(12, IngredientUnit.pcs), 12);
    });
  });

  group('parse / format field helpers', () {
    test('parseIngredientDisplayToBase reads dialog text', () {
      expect(parseIngredientDisplayToBase('1.25', IngredientUnit.g), 1250);
      expect(parseIngredientDisplayToBase('3', IngredientUnit.pcs), 3);
      expect(parseIngredientDisplayToBase('', IngredientUnit.g), 0);
      expect(parseIngredientDisplayToBase('nope', IngredientUnit.ml), 0);
    });

    test('formatIngredientFieldValue for editors', () {
      expect(formatIngredientFieldValue(2000, IngredientUnit.g), '2');
      expect(formatIngredientFieldValue(1250, IngredientUnit.g), '1.250');
      expect(formatIngredientFieldValue(4, IngredientUnit.pcs), '4');
    });
  });

  group('formatIngredientQty / isLowStock', () {
    test('formats grams and kg', () {
      expect(formatIngredientQty(500, IngredientUnit.g), '500 g');
      expect(formatIngredientQty(2000, IngredientUnit.g), '2 kg');
    });

    test('Ingredient.isLowStock', () {
      final low = Ingredient(
        id: 'i1',
        name: 'Flour',
        unit: IngredientUnit.g,
        stockQty: 100,
        lowStockQty: 200,
        updatedAt: '',
      );
      expect(low.isLowStock, isTrue);
      expect(low.copyWith(stockQty: 250).isLowStock, isFalse);
      expect(low.copyWith(lowStockQty: 0).isLowStock, isFalse);
    });
  });
}
