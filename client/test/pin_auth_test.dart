import 'package:bcrypt/bcrypt.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tillsync_client/domain/pin_auth.dart';
import 'package:tillsync_client/domain/validation_limits.dart';

void main() {
  group('isValidPin', () {
    test('accepts ${ValidationLimits.pinMin}–${ValidationLimits.pinMax} digits', () {
      expect(isValidPin('1' * ValidationLimits.pinMin), isTrue);
      expect(isValidPin('1' * ValidationLimits.pinMax), isTrue);
      expect(isValidPin('123456'), isTrue);
    });

    test('rejects too short, too long, non-digits, and blank', () {
      expect(isValidPin('1' * (ValidationLimits.pinMin - 1)), isFalse);
      expect(isValidPin('1' * (ValidationLimits.pinMax + 1)), isFalse);
      expect(isValidPin('12ab'), isFalse);
      expect(isValidPin(''), isFalse);
      expect(isValidPin('  '), isFalse);
    });
  });

  group('verifyCachedPin', () {
    late String hash;

    setUp(() {
      hash = BCrypt.hashpw('1234', BCrypt.gensalt());
    });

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
      expect(verifyCachedPin(pin: '12', pinHash: hash, active: true), isFalse);
    });
  });

  group('adminAllowedOnDevice', () {
    test('blocks admin on waiter device', () {
      expect(
        adminAllowedOnDevice(isWaiterDevice: true, isAdmin: true),
        isFalse,
      );
    });

    test('allows waiter on waiter device and admin on admin device', () {
      expect(
        adminAllowedOnDevice(isWaiterDevice: true, isAdmin: false),
        isTrue,
      );
      expect(
        adminAllowedOnDevice(isWaiterDevice: false, isAdmin: true),
        isTrue,
      );
    });
  });

  group('roleAllowedOnDevice', () {
    test('admin only on desktop; waiter only on phone/tablet', () {
      expect(roleAllowedOnDevice(isWaiterDevice: false, isAdmin: true), isTrue);
      expect(roleAllowedOnDevice(isWaiterDevice: true, isAdmin: false), isTrue);
      expect(roleAllowedOnDevice(isWaiterDevice: true, isAdmin: true), isFalse);
      expect(roleAllowedOnDevice(isWaiterDevice: false, isAdmin: false), isFalse);
    });
  });
}
