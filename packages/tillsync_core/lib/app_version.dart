/// Product version from the root `VERSION` file (injected at build via dart-define).
const String kAppVersion =
    String.fromEnvironment('TILLSYNC_APP_VERSION', defaultValue: '1.0.0');

/// Window / launcher brand name (default TillSync; override with --brand-name).
const String kBrandName =
    String.fromEnvironment('TILLSYNC_BRAND_NAME', defaultValue: 'TillSync');
