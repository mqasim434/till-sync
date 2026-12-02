enum LicenseLifecycle {
  unlicensed,
  active,
  supportExpired,
  trialExpired;

  static LicenseLifecycle fromApi(String? raw) {
    switch (raw) {
      case 'active':
        return LicenseLifecycle.active;
      case 'support_expired':
        return LicenseLifecycle.supportExpired;
      case 'trial_expired':
        return LicenseLifecycle.trialExpired;
      case 'unlicensed':
      default:
        return LicenseLifecycle.unlicensed;
    }
  }
}

class LicenseInfo {
  const LicenseInfo({
    required this.licenseId,
    required this.businessName,
    required this.plan,
    required this.modules,
    required this.maxDevices,
    required this.validUntil,
    required this.trial,
    required this.state,
    required this.devicesUsed,
  });

  final String? licenseId;
  final String? businessName;
  final String? plan;
  final List<String> modules;
  final int maxDevices;
  final String? validUntil;
  final bool trial;
  final LicenseLifecycle state;
  final int devicesUsed;

  factory LicenseInfo.unlicensed() => const LicenseInfo(
        licenseId: null,
        businessName: null,
        plan: null,
        modules: ['core'],
        maxDevices: 1,
        validUntil: null,
        trial: false,
        state: LicenseLifecycle.unlicensed,
        devicesUsed: 0,
      );

  factory LicenseInfo.fromJson(Map<String, dynamic> json) {
    final modules = (json['modules'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();
    return LicenseInfo(
      licenseId: json['license_id'] as String?,
      businessName: json['business_name'] as String?,
      plan: json['plan'] as String?,
      modules: modules.isEmpty ? const ['core'] : modules,
      maxDevices: (json['max_devices'] as num?)?.toInt() ?? 1,
      validUntil: json['valid_until'] as String?,
      trial: json['trial'] == true,
      state: LicenseLifecycle.fromApi(json['state'] as String?),
      devicesUsed: (json['devices_used'] as num?)?.toInt() ?? 0,
    );
  }

  bool get isActivated => state != LicenseLifecycle.unlicensed;
  bool get canCreateOrders => state != LicenseLifecycle.trialExpired;
}

enum ModuleAvailability { active, notInLicense, reserved }

class ModuleInfo {
  const ModuleInfo({
    required this.id,
    required this.name,
    required this.dependsOn,
    required this.state,
    this.reserved = false,
  });

  final String id;
  final String name;
  final List<String> dependsOn;
  final ModuleAvailability state;
  final bool reserved;

  bool get isActive => state == ModuleAvailability.active;

  factory ModuleInfo.fromJson(Map<String, dynamic> json) {
    final stateRaw = json['state'] as String? ?? 'not_in_license';
    final state = switch (stateRaw) {
      'active' => ModuleAvailability.active,
      'reserved' => ModuleAvailability.reserved,
      _ => ModuleAvailability.notInLicense,
    };
    return ModuleInfo(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      dependsOn: (json['dependsOn'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      state: state,
      reserved: json['reserved'] == true || state == ModuleAvailability.reserved,
    );
  }
}
