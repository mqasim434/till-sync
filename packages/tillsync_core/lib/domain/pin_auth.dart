import 'package:bcrypt/bcrypt.dart';

import 'validation_limits.dart';

/// True when [pin] is 4–8 digits (see [ValidationLimits.pinMin] / [pinMax]).
bool isValidPin(String pin) {
  final trimmed = pin.trim();
  return trimmed.length >= ValidationLimits.pinMin &&
      trimmed.length <= ValidationLimits.pinMax &&
      RegExp(r'^\d+$').hasMatch(trimmed);
}

/// Offline / cached-credential check used when the host is unreachable.
bool verifyCachedPin({
  required String pin,
  required String? pinHash,
  required bool active,
}) {
  if (!active || pinHash == null || pinHash.isEmpty) return false;
  if (!isValidPin(pin)) return false;
  try {
    return BCrypt.checkpw(pin.trim(), pinHash);
  } catch (_) {
    return false;
  }
}

/// Phase 2+: apps are separate binaries. Both roles may sign in; each app's
/// shell routes admins / waiters to the right UX (e.g. AdminOnTabletScreen).
bool adminAllowedOnDevice({required bool isWaiterDevice, required bool isAdmin}) {
  return true;
}

/// Phase 2+: allow admin and waiter on either app; UI decides the screen.
bool roleAllowedOnDevice({required bool isWaiterDevice, required bool isAdmin}) {
  return true;
}
