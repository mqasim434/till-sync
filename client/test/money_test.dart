import 'package:flutter_test/flutter_test.dart';
import 'package:tillsync_client/domain/models/models.dart';

void main() {
  group('Money.parseToCents / tryParseToCents', () {
    test('parses decimals and commas', () {
      expect(Money.tryParseToCents('12.50'), 1250);
      expect(Money.tryParseToCents('1,250.00'), 125000);
      expect(Money.parseToCents('0.99'), 99);
    });

    test('rejects empty / invalid / negative', () {
      expect(Money.tryParseToCents(''), isNull);
      expect(Money.tryParseToCents('abc'), isNull);
      expect(Money.tryParseToCents('-1'), isNull);
      expect(Money.parseToCents(''), 0);
    });
  });

  group('Money.format', () {
    test('formats PKR and USD with tabular cents', () {
      expect(Money.format(1250, 'PKR'), 'Rs 12.50');
      expect(Money.format(1250, 'USD'), r'$12.50');
      expect(Money.format(-50, 'PKR'), '-Rs 0.50');
    });
  });
}
