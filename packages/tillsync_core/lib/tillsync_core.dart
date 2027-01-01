library tillsync_core;

export 'app_kind.dart';
export 'app_version.dart';
export 'device.dart';
export 'host_process.dart';
export 'noop_host_process.dart';
export 'providers.dart';

export 'domain/floor_selection.dart';
export 'domain/ingredient_qty.dart';
export 'domain/license/license_models.dart';
export 'domain/models/customer.dart';
export 'domain/models/models.dart';
export 'domain/module_access.dart';
export 'domain/outbox_policy.dart';
export 'domain/pin_auth.dart';
export 'domain/stock_availability.dart';
export 'domain/validation_limits.dart';

export 'data/api/api_client.dart';
export 'data/api/discovery_service.dart';
export 'data/audio/order_alert_player.dart';
export 'data/biometrics/fingerprint_scanner.dart';
// Do not export app_database.dart here — Drift table/data class names collide
// with domain models (Product, Order, …). Import it directly when needed.
export 'data/local_db/local_db.dart';
export 'data/prefs/app_prefs.dart';
export 'data/sync/sync_engine.dart';
