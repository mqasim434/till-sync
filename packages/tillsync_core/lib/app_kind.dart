/// Which Flutter app binary is running.
///
/// Set once from each app's `main()` before [runApp].
enum TillSyncAppId { admin, waiter }

TillSyncAppId tillsyncAppId = TillSyncAppId.admin;

bool get isWaiterApp => tillsyncAppId == TillSyncAppId.waiter;

bool get isAdminApp => tillsyncAppId == TillSyncAppId.admin;
