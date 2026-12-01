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

/// Admin accounts must not sign in on waiter-only devices.
bool adminAllowedOnDevice({required bool isWaiterDevice, required bool isAdmin}) {
  if (isWaiterDevice && isAdmin) return false;
  return true;
}

/// Temporary device lock: admin → desktop only; waiter → phone/tablet only.
bool roleAllowedOnDevice({required bool isWaiterDevice, required bool isAdmin}) {
  if (isWaiterDevice && isAdmin) return false;
  if (!isWaiterDevice && !isAdmin) return false;
  return true;
}
