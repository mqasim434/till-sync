library tillsync_ui;

export 'theme/app_theme.dart';
export 'theme/tillsync_tokens.dart';

// Prefer legacy QtyStepper / SegmentedTabs (still used by screens) over kit duplicates.
export 'widgets/ui/ui.dart' hide QtyStepper, SegmentedTabs;

export 'shared/app_logo.dart';
export 'shared/product_photo.dart';
export 'shared/status_bar.dart';
export 'shared/top_bar.dart';

// Legacy Ink & Ember helpers still used by existing screens.
export 'legacy/theme/app_colors.dart';
export 'legacy/widgets/connection_chip.dart';
export 'legacy/widgets/money_text.dart';
export 'legacy/widgets/page_header.dart';
export 'legacy/widgets/qty_stepper.dart';
export 'legacy/widgets/segmented_tabs.dart';
export 'legacy/widgets/status_badge.dart';
export 'legacy/widgets/table_chip.dart';

// Shared auth / pairing / order-building screens (admin + waiter).
export 'screens/host_qr_scan_screen.dart';
export 'screens/host_setup_screen.dart';
export 'screens/login_screen.dart';
export 'screens/manual_host_screen.dart';
export 'screens/menu_order_builder.dart';
