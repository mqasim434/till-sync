import 'package:flutter_test/flutter_test.dart';
import 'package:tillsync_core/tillsync_core.dart';

void main() {
  group('launcherTileKind / allowed_modules', () {
    test('core tiles show when licensed and user allow-list is null', () {
      expect(
        launcherTileKind(
          tileId: 'booth',
          moduleId: 'core',
          isAdmin: true,
          isLicensed: true,
          isExplicitAddOn: false,
          userAllowedModules: null,
        ),
        LauncherTileKind.active,
      );
    });

    test('tables tile becomes add-on when not licensed', () {
      expect(
        launcherTileKind(
          tileId: 'tables',
          moduleId: 'tables',
          isAdmin: true,
          isLicensed: false,
          isExplicitAddOn: false,
          userAllowedModules: null,
        ),
        LauncherTileKind.addOn,
      );
    });

    test('user allow-list hides licensed modules the user may not open', () {
      expect(
        launcherTileKind(
          tileId: 'stock',
          moduleId: 'inventory',
          isAdmin: false,
          isLicensed: true,
          isExplicitAddOn: false,
          userAllowedModules: const ['core', 'waiter'],
        ),
        LauncherTileKind.hidden,
      );
      expect(
        userMayAccessModule(
          moduleId: 'inventory',
          tileId: 'stock',
          userAllowedModules: const ['core', 'waiter'],
        ),
        isFalse,
      );
      expect(
        userMayAccessModule(
          moduleId: 'core',
          tileId: 'booth',
          userAllowedModules: const ['core', 'waiter'],
        ),
        isTrue,
      );
    });

    test('settings only for admin', () {
      expect(
        launcherTileKind(
          tileId: 'settings',
          moduleId: 'core',
          isAdmin: false,
          isLicensed: true,
          isExplicitAddOn: false,
          userAllowedModules: null,
        ),
        LauncherTileKind.hidden,
      );
      expect(
        launcherTileKind(
          tileId: 'settings',
          moduleId: 'core',
          isAdmin: true,
          isLicensed: true,
          isExplicitAddOn: false,
          userAllowedModules: null,
        ),
        LauncherTileKind.active,
      );
    });

    test('activeLauncherModuleIds filters catalog by license + allow-list', () {
      const catalog = [
        (tileId: 'booth', moduleId: 'core', addOn: false),
        (tileId: 'tables', moduleId: 'tables', addOn: false),
        (tileId: 'stock', moduleId: 'inventory', addOn: false),
        (tileId: 'rider', moduleId: 'rider', addOn: true),
      ];
      final licensed = {'core', 'tables'};
      final active = activeLauncherModuleIds(
        catalog: catalog,
        isLicensed: licensed.contains,
        userAllowedModules: const ['core'],
        isAdmin: true,
      );
      expect(active, equals({'core'}));
      expect(isReservedModuleId('rider'), isTrue);
      expect(isReservedModuleId('tables'), isFalse);
    });
  });
}
