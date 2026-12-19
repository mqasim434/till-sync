import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/business_day.dart';
import '../../domain/models/models.dart';

class AppPrefs {
  AppPrefs(this._prefs);

  final SharedPreferences _prefs;

  static const _userId = 'user_id';
  static const _name = 'user_name';
  static const _role = 'role';
  static const _host = 'host_base_url';
  static const _hostId = 'host_id';
  static const _bdId = 'business_day_id';
  static const _bdKey = 'business_day_key';
  static const _bdStarted = 'business_day_started_at';
  static const _bdPrevId = 'prev_business_day_id';
  static const _bdPrevKey = 'prev_business_day_key';
  static const _bdPrevStarted = 'prev_business_day_started_at';
  static const _bdPrevEnded = 'prev_business_day_ended_at';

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
      hostId: _prefs.getString(_hostId),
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
  }

  BusinessDayState? readBusinessDay() {
    final id = _prefs.getString(_bdId);
    final key = _prefs.getString(_bdKey);
    final started = _prefs.getString(_bdStarted);
    if (id == null || id.isEmpty || started == null || started.isEmpty) return null;
    BusinessDay? previous;
    final prevId = _prefs.getString(_bdPrevId);
    final prevStarted = _prefs.getString(_bdPrevStarted);
    if (prevId != null && prevId.isNotEmpty && prevStarted != null && prevStarted.isNotEmpty) {
      previous = BusinessDay(
        id: prevId,
        dayKey: _prefs.getString(_bdPrevKey) ?? '',
        startedAt: prevStarted,
        endedAt: _prefs.getString(_bdPrevEnded),
      );
    }
    return BusinessDayState(
      current: BusinessDay(id: id, dayKey: key ?? '', startedAt: started),
      previous: previous,
    );
  }

  Future<void> saveBusinessDay(BusinessDayState state) async {
    await _prefs.setString(_bdId, state.current.id);
    await _prefs.setString(_bdKey, state.current.dayKey);
    await _prefs.setString(_bdStarted, state.current.startedAt);
    final previous = state.previous;
    if (previous == null) {
      await _prefs.remove(_bdPrevId);
      await _prefs.remove(_bdPrevKey);
      await _prefs.remove(_bdPrevStarted);
      await _prefs.remove(_bdPrevEnded);
      return;
    }
    await _prefs.setString(_bdPrevId, previous.id);
    await _prefs.setString(_bdPrevKey, previous.dayKey);
    await _prefs.setString(_bdPrevStarted, previous.startedAt);
    await _setOrRemove(_bdPrevEnded, previous.endedAt);
  }

  Future<void> _setOrRemove(String key, String? value) async {
    if (value == null || value.isEmpty) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, value);
    }
  }
}
