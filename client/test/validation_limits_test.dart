import 'package:flutter_test/flutter_test.dart';
import 'package:tillsync_client/domain/validation_limits.dart';

/// Keep these in lockstep with `server/src/validation/limits.ts`.
void main() {
  group('ValidationLimits match server Limits', () {
    test('order / cart fields', () {
      expect(ValidationLimits.tableNumber, 40);
      expect(ValidationLimits.orderNote, 400);
    });

    test('catalog fields', () {
      expect(ValidationLimits.productName, 120);
      expect(ValidationLimits.variantName, 80);
      expect(ValidationLimits.categoryName, 40);
      expect(ValidationLimits.orderNote, 400); // product description
    });

    test('users / auth', () {
      expect(ValidationLimits.userName, 80);
      expect(ValidationLimits.pinMin, 4);
      expect(ValidationLimits.pinMax, 8);
    });

    test('settings (includes address production bug guard)', () {
      expect(ValidationLimits.restaurantName, 80);
      expect(ValidationLimits.contactPhone, 40);
      expect(ValidationLimits.restaurantAddress, 240);
      expect(ValidationLimits.printerName, 200);
    });

    test('floor plan', () {
      expect(ValidationLimits.hallName, 60);
      expect(ValidationLimits.diningTableName, 40);
    });

    test('stock / staff', () {
      expect(ValidationLimits.ingredientName, 80);
      expect(ValidationLimits.inventoryNote, 200);
      expect(ValidationLimits.staffName, 80);
      expect(ValidationLimits.staffPhone, 40);
      expect(ValidationLimits.staffEmail, 120);
      expect(ValidationLimits.staffJobTitle, 80);
      expect(ValidationLimits.staffNotes, 400);
    });

    test('expenses', () {
      expect(ValidationLimits.expenseTitle, 120);
      expect(ValidationLimits.expenseDescription, 400);
    });
  });
}
