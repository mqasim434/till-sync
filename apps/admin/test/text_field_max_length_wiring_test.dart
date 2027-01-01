import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Regression guard: every bounded text field must wire `maxLength` to
/// `ValidationLimits.*` so users cannot type past the host Zod caps
/// (e.g. settings address was rejected at 241 chars in production).
void main() {
  final cwd = Directory.current.path;
  final adminRoot = cwd.endsWith('admin')
      ? Directory.current
      : Directory('$cwd/apps/admin');
  final repoRoot = cwd.endsWith('admin')
      ? adminRoot.parent.parent
      : Directory(cwd);
  final uiRoot = Directory('${repoRoot.path}/packages/tillsync_ui');

  String read(String relative, {Directory? root}) {
    final base = root ?? adminRoot;
    final file = File('${base.path}/$relative');
    expect(file.existsSync(), isTrue, reason: 'missing $relative');
    return file.readAsStringSync();
  }

  void expectContains(String relative, List<String> needles, {Directory? root}) {
    final src = read(relative, root: root);
    for (final needle in needles) {
      expect(
        src.contains(needle),
        isTrue,
        reason: '$relative must contain `$needle`',
      );
    }
  }

  group('settings', () {
    test('restaurant identity fields use ValidationLimits', () {
      expectContains('lib/presentation/admin/settings_screen.dart', [
        'maxLength: ValidationLimits.restaurantName',
        'maxLength: ValidationLimits.contactPhone',
        'maxLength: ValidationLimits.restaurantAddress',
      ]);
    });
  });

  group('customers', () {
    test('caller name card and customer dialog use ValidationLimits', () {
      const fields = [
        'maxLength: ValidationLimits.customerName',
        'maxLength: ValidationLimits.customerPhone',
      ];
      expectContains('lib/presentation/calls/call_overlay.dart', fields);
      expectContains('lib/presentation/admin/customers_screen.dart', [
        ...fields,
        'maxLength: ValidationLimits.customerNotes',
      ]);
    });
  });

  group('cart / orders', () {
    test('table/ref and customer name use ValidationLimits', () {
      expectContains(
        'lib/screens/menu_order_builder.dart',
        [
          'maxLength: ValidationLimits.tableNumber',
          'maxLength: ValidationLimits.orderNote',
        ],
        root: uiRoot,
      );
    });
  });

  group('products', () {
    test('product dialog fields use ValidationLimits', () {
      expectContains('lib/presentation/admin/products_screen.dart', [
        'maxLength: ValidationLimits.productName',
        'maxLength: ValidationLimits.orderNote',
        'maxLength: ValidationLimits.variantName',
        'maxLength: ValidationLimits.categoryName',
      ]);
    });
  });

  group('users / login', () {
    test('user name and PIN caps', () {
      expectContains('lib/presentation/admin/users_screen.dart', [
        'maxLength: ValidationLimits.userName',
        'maxLength: ValidationLimits.pinMax',
      ]);
      expectContains(
        'lib/screens/login_screen.dart',
        ['maxLength: ValidationLimits.userName'],
        root: uiRoot,
      );
    });
  });

  group('halls & tables', () {
    test('hall and table name caps', () {
      expectContains('lib/presentation/admin/halls_tables_screen.dart', [
        'maxLength: ValidationLimits.hallName',
        'maxLength: ValidationLimits.diningTableName',
      ]);
    });
  });

  group('stock', () {
    test('ingredient name and inventory note caps', () {
      expectContains('lib/presentation/admin/stock_screen.dart', [
        'maxLength: ValidationLimits.ingredientName',
        'maxLength: ValidationLimits.inventoryNote',
      ]);
    });
  });

  group('staff', () {
    test('employee string fields use ValidationLimits', () {
      expectContains('lib/presentation/admin/staff_management_screen.dart', [
        'maxLength: ValidationLimits.staffName',
        'maxLength: ValidationLimits.staffPhone',
        'maxLength: ValidationLimits.staffEmail',
        'maxLength: ValidationLimits.staffJobTitle',
        'maxLength: ValidationLimits.staffNotes',
      ]);
    });
  });

  group('expenses', () {
    test('expense form fields use ValidationLimits', () {
      expectContains('lib/presentation/admin/expenses_screen.dart', [
        'maxLength: ValidationLimits.expenseTitle',
        'maxLength: ValidationLimits.expenseDescription',
        'maxLength: ValidationLimits.categoryName',
      ]);
    });
  });
}
