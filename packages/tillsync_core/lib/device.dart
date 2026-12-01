import 'package:flutter/foundation.dart';

/// Phones and tablets (Android / iOS). Admin desktop is Windows / macOS / Linux.
bool get isWaiterDevice {
  if (kIsWeb) return false;
  return defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
}
