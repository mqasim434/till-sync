import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/models.dart';

class AppPrefs {
  AppPrefs(this._prefs);

  final SharedPreferences _prefs;

  static const _userId = 'user_id';
  static const _name = 'user_name';
  static const _role = 'role';
  static const _host = 'host_base_url';

  static Future<AppPrefs> init() async {
    final prefs = await SharedPreferences.getInstance();
    return AppPrefs(prefs);
  }

  DeviceSession read() {
    final roleRaw = _prefs.getString(_role);
    return DeviceSession(
      userId: _prefs.getString(_userId),
      name: _prefs.getString(_name),
      role: roleRaw == 'admin'
          ? UserRole.admin
          : roleRaw == 'waiter'
              ? UserRole.waiter
              : null,
      hostBaseUrl: _prefs.getString(_host),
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
  }

  Future<void> _setOrRemove(String key, String? value) async {
    if (value == null) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, value);
    }
  }
}
