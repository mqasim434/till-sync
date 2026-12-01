import 'package:bcrypt/bcrypt.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tillsync_core/domain/pin_auth.dart';
import 'package:tillsync_core/domain/validation_limits.dart';

void main() {
  group('isValidPin', () {
    test('accepts 4–8 digits', () {
      expect(isValidPin('1234'), isTrue);
      expect(isValidPin('12345678'), isTrue);
    });

    test('rejects too short, too long, non-digits, and blank', () {
      expect(isValidPin('123'), isFalse);
      expect(isValidPin('123456789'), isFalse);
      expect(isValidPin('12ab'), isFalse);
      expect(isValidPin(''), isFalse);
      expect(isValidPin('  '), isFalse);
    });
  });

  group('verifyCachedPin', () {
    final hash = BCrypt.hashpw('1234', BCrypt.gensalt());

    test('accepts correct PIN for an active user', () {
      expect(
        verifyCachedPin(pin: '1234', pinHash: hash, active: true),
        isTrue,
      );
    });

    test('rejects wrong PIN', () {
      expect(
        verifyCachedPin(pin: '9999', pinHash: hash, active: true),
        isFalse,
      );
    });

    test('rejects inactive user even with correct PIN', () {
      expect(
        verifyCachedPin(pin: '1234', pinHash: hash, active: false),
        isFalse,
      );
    });

    test('rejects missing or empty hash', () {
      expect(verifyCachedPin(pin: '1234', pinHash: null, active: true), isFalse);
      expect(verifyCachedPin(pin: '1234', pinHash: '', active: true), isFalse);
    });

    test('rejects invalid PIN length before bcrypt', () {
      expect(
        verifyCachedPin(pin: '12', pinHash: hash, active: true),
        isFalse,
      );
    });
  });

  group('adminAllowedOnDevice / roleAllowedOnDevice', () {
    test('Phase 2: both roles allowed on either form factor', () {
      expect(adminAllowedOnDevice(isWaiterDevice: true, isAdmin: true), isTrue);
      expect(adminAllowedOnDevice(isWaiterDevice: true, isAdmin: false), isTrue);
      expect(adminAllowedOnDevice(isWaiterDevice: false, isAdmin: true), isTrue);

      expect(roleAllowedOnDevice(isWaiterDevice: false, isAdmin: true), isTrue);
      expect(roleAllowedOnDevice(isWaiterDevice: true, isAdmin: false), isTrue);
      expect(roleAllowedOnDevice(isWaiterDevice: true, isAdmin: true), isTrue);
      expect(roleAllowedOnDevice(isWaiterDevice: false, isAdmin: false), isTrue);
    });

    test('pin length constants still match ValidationLimits', () {
      expect(ValidationLimits.pinMin, 4);
      expect(ValidationLimits.pinMax, 8);
    });
  });
}
