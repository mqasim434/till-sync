import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/models.dart';

class AppPrefs {
  AppPrefs(this._prefs);

  final SharedPreferences _prefs;

  static const _userId = 'user_id';
  static const _name = 'user_name';
  static const _role = 'role';
  static const _host = 'host_base_url';
  static const _hostId = 'host_id';
  static const _deviceId = 'device_id';
  static const _allowedModules = 'allowed_modules';
  static const _displayToken = 'display_token';

  static Future<AppPrefs> init() async {
    final prefs = await SharedPreferences.getInstance();
    return AppPrefs(prefs);
  }

  /// Stable per-install id for license device limits.
  String ensureDeviceId() {
    final existing = _prefs.getString(_deviceId)?.trim();
    if (existing != null && existing.isNotEmpty) return existing;
    final id = const Uuid().v4();
    _prefs.setString(_deviceId, id);
    return id;
  }

  String? readDeviceId() => _prefs.getString(_deviceId);

  DeviceSession read() {
    final roleRaw = _prefs.getString(_role);
    final allowedRaw = _prefs.getString(_allowedModules);
    List<String>? allowed;
    if (allowedRaw != null && allowedRaw.isNotEmpty) {
      try {
        final decoded = allowedRaw.split(',').where((e) => e.isNotEmpty).toList();
        allowed = decoded;
      } catch (_) {
        allowed = null;
      }
    }
    return DeviceSession(
      userId: _prefs.getString(_userId),
      name: _prefs.getString(_name),
      role: roleRaw == 'admin'
          ? UserRole.admin
          : roleRaw == 'waiter'
              ? UserRole.waiter
              : roleRaw == 'kitchen'
                  ? UserRole.kitchen
                  : null,
      hostBaseUrl: _prefs.getString(_host),
      hostId: _prefs.getString(_hostId),
      allowedModules: allowed,
      displayToken: _prefs.getString(_displayToken),
    );
  }

  Future<void> save(DeviceSession session) async {
    await _setOrRemove(_userId, session.userId);
    await _setOrRemove(_name, session.name);
    if (session.role == null) {
      await _prefs.remove(_role);
    } else {
      await _prefs.setString(_role, session.role!.name);
    }
    await _setOrRemove(_host, session.hostBaseUrl);
    await _setOrRemove(_hostId, session.hostId);
    if (session.allowedModules == null) {
      await _prefs.remove(_allowedModules);
    } else {
      await _prefs.setString(_allowedModules, session.allowedModules!.join(','));
    }
    await _setOrRemove(_displayToken, session.displayToken);
  }

  Future<void> _setOrRemove(String key, String? value) async {
    if (value == null || value.isEmpty) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, value);
    }
  }
}
