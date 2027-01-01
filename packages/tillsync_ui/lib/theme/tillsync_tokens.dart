import 'package:flutter/material.dart';

/// Design tokens from `client/tillsync-ui/DESIGN_SPEC.md` §2.
/// Screens and the widget kit must use these — never hardcode colours or sizes.

class TsColors {
  TsColors._();

  static const wallBase = Color(0xFF0F2A2E);
  static const wallHill1 = Color(0xFF163F42);
  static const wallHill2 = Color(0xFF11342F);
  static const wallHill3 = Color(0xFF0A221F);
  static const wallMoon = Color(0xD9F2D7A6); // #F2D7A6 at 85% opacity

  /// Launcher mascot (bottom-right walker) — warm tones on the night hills.
  static const mascotSkin = Color(0xFFF2D7A6);
  static const mascotHair = Color(0xFF2A1A00);
  static const mascotShirt = Color(0xFFFFF7EA);
  static const mascotPants = Color(0xFF163F42);
  static const mascotShoe = Color(0xFF0A221F);
  static const mascotFood = Color(0xFFC23B5E);
  static const mascotDrink = Color(0xFF2F6FDB);

  /// Default brand accent; override via [AppTheme.light] / settings later.
  static const accent = Color(0xFFF2A541);
  static const onAccent = Color(0xFF2A1A00);

  static const surface = Color(0xFFF7F5F0);
  static const surfaceRaised = Color(0xFFFFFFFF);
  static const titleBar = Color(0xFFEFECE4);
  static const segmentBg = Color(0xFFE9E5DB);

  static const border = Color(0xFFE2DED4);
  static const borderCard = Color(0xFFE7E3DA);
  static const borderInput = Color(0xFFD9D4C8);
  static const divider = Color(0xFFF1EEE6);

  static const selectedRow = Color(0xFFFFF7EA);
  static const selectedBorder = Color(0xFFF0CB8E);

  static const textPrimary = Color(0xFF1F1F1C);
  static const textBody = Color(0xFF3D3A33);
  static const textSecondary = Color(0xFF55524A);
  static const textMuted = Color(0xFF6A665C);

  static const danger = Color(0xFF9B2C1A);
  static const kdsBg = Color(0xFF0E1B1D);

  static const glassFill = Color(0x8C08181A); // rgba(8,24,26,0.55)
  static const glassBorder = Color(0x2EFFFFFF); // ~18% white
  static const glassBorderSoft = Color(0x24FFFFFF); // ~14% white
  static const glassText2 = Color(0xBFFFFFFF); // 75% white
}

class TsPillColors {
  const TsPillColors({required this.background, required this.foreground});

  final Color background;
  final Color foreground;
}

class TsPills {
  TsPills._();

  static const green = TsPillColors(background: Color(0xFFDDEFE4), foreground: Color(0xFF165236));
  static const blue = TsPillColors(background: Color(0xFFDCE8F7), foreground: Color(0xFF163F75));
  static const amber = TsPillColors(background: Color(0xFFFBE7CC), foreground: Color(0xFF7A4300));
  static const purple = TsPillColors(background: Color(0xFFE7E0FA), foreground: Color(0xFF3E2A87));
  static const red = TsPillColors(background: Color(0xFFF8D9D2), foreground: Color(0xFF7A2414));
  static const gray = TsPillColors(background: Color(0xFFECE9E2), foreground: Color(0xFF4A4740));
}

class TsModules {
  TsModules._();

  /// Order booth uses [TsColors.accent] / [TsColors.onAccent] for the icon.
  static const orderBooth = TsColors.accent;
  static const menu = Color(0xFF2F6FDB);
  static const products = Color(0xFF0F7A5E);
  static const orders = Color(0xFF6D4AE0);
  static const sales = Color(0xFFC23B5E);
  static const dailyReport = Color(0xFF2E6E96);
  static const analytics = Color(0xFF17807A);
  static const tables = Color(0xFF8A5A2B);
  static const kitchen = Color(0xFFC2410C);
  static const staff = Color(0xFF4361D8);
  static const users = Color(0xFF475569);
  static const customers = Color(0xFF1B7F4B);
  static const settings = Color(0xFF4B5563);
  static const rider = Color(0xFF0E7490);
}

class TsText {
  TsText._();

  static const inter = 'Inter';
  static const fontPackage = 'tillsync_ui';
  static const spaceGrotesk = 'SpaceGrotesk';

  static const clock = TextStyle(
    fontFamily: spaceGrotesk,
    package: fontPackage,
    fontSize: 112,
    fontWeight: FontWeight.w500,
    letterSpacing: 112 * -0.03,
    height: 1.0,
    color: Colors.white,
  );

  static const display = TextStyle(
    fontFamily: spaceGrotesk,
    package: fontPackage,
    fontSize: 34,
    fontWeight: FontWeight.w600,
    height: 1.15,
    color: Colors.white,
  );

  static const h1 = TextStyle(
    fontFamily: spaceGrotesk,
    package: fontPackage,
    fontSize: 22,
    fontWeight: FontWeight.w600,
    height: 1.2,
    color: TsColors.textPrimary,
  );

  static const h1Kpi = TextStyle(
    fontFamily: spaceGrotesk,
    package: fontPackage,
    fontSize: 26,
    fontWeight: FontWeight.w600,
    height: 1.15,
    color: TsColors.textPrimary,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const h2 = TextStyle(
    fontFamily: spaceGrotesk,
    package: fontPackage,
    fontSize: 18,
    fontWeight: FontWeight.w600,
    height: 1.25,
    color: TsColors.textPrimary,
  );

  static const h2Large = TextStyle(
    fontFamily: spaceGrotesk,
    package: fontPackage,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    height: 1.25,
    color: TsColors.textPrimary,
  );

  static const h3 = TextStyle(
    fontFamily: spaceGrotesk,
    package: fontPackage,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 1.25,
    color: TsColors.textPrimary,
  );

  static const h3Large = TextStyle(
    fontFamily: spaceGrotesk,
    package: fontPackage,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    height: 1.25,
    color: TsColors.textPrimary,
  );

  static const body = TextStyle(
    fontFamily: inter,
    package: fontPackage,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.35,
    color: TsColors.textPrimary,
  );

  static const bodyStrong = TextStyle(
    fontFamily: inter,
    package: fontPackage,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 1.35,
    color: TsColors.textPrimary,
  );

  static const label = TextStyle(
    fontFamily: inter,
    package: fontPackage,
    fontSize: 13,
    fontWeight: FontWeight.w500,
    height: 1.3,
    color: TsColors.textBody,
  );

  static const caption = TextStyle(
    fontFamily: inter,
    package: fontPackage,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    height: 1.3,
    color: TsColors.textMuted,
  );

  static const captionStrong = TextStyle(
    fontFamily: inter,
    package: fontPackage,
    fontSize: 12,
    fontWeight: FontWeight.w600,
    height: 1.3,
    color: TsColors.textSecondary,
  );

  static const tableHeader = TextStyle(
    fontFamily: inter,
    package: fontPackage,
    fontSize: 12,
    fontWeight: FontWeight.w600,
    height: 1.3,
    letterSpacing: 0.48,
    color: TsColors.textMuted,
  );
}

class TsRadius {
  TsRadius._();

  static const input = 10.0;
  static const button = 10.0;
  static const chip = 999.0;
  static const card = 16.0;
  static const window = 18.0;
  static const panel = 20.0;
  static const tabletPanel = 22.0;
  static const tile = 22.0;
  static const dockItem = 14.0;
  static const phoneFrame = 44.0;
}

class TsSpace {
  TsSpace._();

  static const s4 = 4.0;
  static const s6 = 6.0;
  static const s8 = 8.0;
  static const s10 = 10.0;
  static const s12 = 12.0;
  static const s14 = 14.0;
  static const s16 = 16.0;
  static const s18 = 18.0;
  static const s20 = 20.0;
  static const s24 = 24.0;
  static const s28 = 28.0;
  static const s32 = 32.0;

  static const cardPadding = 18.0;
  static const windowPadV = 20.0;
  static const windowPadH = 24.0;
}

class TsSize {
  TsSize._();

  static const buttonHeight = 40.0;
  static const buttonPrimaryMin = 46.0;
  static const buttonPrimaryMax = 56.0;
  static const inputHeight = 40.0;
  static const chipPadV = 7.0;
  static const chipPadH = 14.0;
  static const tableCellPadV = 11.0;
  static const tableCellPadH = 12.0;
  static const touchTarget = 44.0;

  static const windowInsetH = 64.0;
  static const windowInsetTop = 60.0;
  static const windowInsetBottom = 28.0;
  static const windowInsetHCompact = 24.0;
  static const titleBarHeight = 48.0;

  static const launcherTile = 84.0;
  static const launcherIcon = 38.0;
  /// Larger tiles when the admin window is maximised / full desktop.
  static const launcherTileMax = 104.0;
  static const launcherIconMax = 46.0;
  static const launcherColumns = 6;
  static const launcherColumnsCompact = 5;
  static const launcherColumnsMax = 7;
  static const launcherRowGap = 16.0;

  static const dockTile = 52.0;
  static const dockBottom = 22.0;

  static const menuBarHeight = 40.0;
  static const sideNavMin = 190.0;
  static const sideNavMax = 220.0;
}

/// Shared layout breakpoints (logical pixels).
class TsBreak {
  TsBreak._();

  /// Phone vs tablet via [MediaQueryData.shortestSide].
  static const phone = 600.0;

  /// Comfortable orders master–detail (list + detail side by side).
  static const masterDetail = 800.0;

  /// Waiter menu product grid: 2 → 3 columns.
  static const menuGrid = 900.0;

  /// Kitchen KDS: tabbed columns below this, 3-up board above.
  static const kdsColumns = 900.0;

  /// Hall display: stack preparing/ready boards below this width.
  static const displaySplit = 800.0;
}

/// True for phone-class devices in any orientation.
bool isPhoneLayout(BuildContext context) =>
    MediaQuery.sizeOf(context).shortestSide < TsBreak.phone;

/// Wide enough for orders list + detail panes without squeeze.
bool isComfortableMasterDetail(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= TsBreak.masterDetail;

/// Kitchen display can show New / Preparing / Ready side by side.
bool isKitchenBoardWide(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= TsBreak.kdsColumns;

/// Hall display can show preparing + ready boards side by side.
bool isHallDisplayWide(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= TsBreak.displaySplit;

/// Adaptive grid columns for hall-display number tiles.
int hallDisplayGridColumns(double width) {
  if (width < 520) return 2;
  if (width < 900) return 3;
  if (width < 1400) return 4;
  return 5;
}

/// Scale factor for display typography (phone → Windows TV/desktop).
double displayTypeScale(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  if (w < 600) return 0.72;
  if (w < 900) return 0.88;
  if (w < 1400) return 1.0;
  return 1.15;
}