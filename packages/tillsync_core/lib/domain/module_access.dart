// Pure helpers for license / per-user module visibility on the counter launcher.

enum LauncherTileKind { active, addOn, hidden }

bool isReservedModuleId(String id) {
  return id == 'rider' ||
      id == 'online_ordering' ||
      id.startsWith('tax_');
}

/// Null [userAllowedModules] means role default (all licensed modules).
bool userMayAccessModule({
  required String moduleId,
  required String tileId,
  required List<String>? userAllowedModules,
}) {
  if (userAllowedModules == null) return true;
  return userAllowedModules.contains(moduleId) ||
      userAllowedModules.contains(tileId);
}

/// Decide how a launcher tile should appear given license + user allow-list.
LauncherTileKind launcherTileKind({
  required String tileId,
  required String moduleId,
  required bool isAdmin,
  required bool isLicensed,
  required bool isExplicitAddOn,
  required List<String>? userAllowedModules,
}) {
  if (tileId == 'settings') {
    return isAdmin ? LauncherTileKind.active : LauncherTileKind.hidden;
  }

  if (moduleId == 'rider' || isExplicitAddOn) {
    return isLicensed ? LauncherTileKind.hidden : LauncherTileKind.addOn;
  }

  final userOk = userMayAccessModule(
    moduleId: moduleId,
    tileId: tileId,
    userAllowedModules: userAllowedModules,
  );

  if (isLicensed && userOk) return LauncherTileKind.active;
  if (!isLicensed && !isReservedModuleId(moduleId)) {
    return LauncherTileKind.addOn;
  }
  return LauncherTileKind.hidden;
}

/// Active (non–add-on) module ids a user can open, for tests and gates.
Set<String> activeLauncherModuleIds({
  required Iterable<({String tileId, String moduleId, bool addOn})> catalog,
  required bool Function(String moduleId) isLicensed,
  required List<String>? userAllowedModules,
  required bool isAdmin,
}) {
  final out = <String>{};
  for (final m in catalog) {
    final kind = launcherTileKind(
      tileId: m.tileId,
      moduleId: m.moduleId,
      isAdmin: isAdmin,
      isLicensed: isLicensed(m.moduleId),
      isExplicitAddOn: m.addOn,
      userAllowedModules: userAllowedModules,
    );
    if (kind == LauncherTileKind.active) out.add(m.moduleId);
  }
  return out;
}
