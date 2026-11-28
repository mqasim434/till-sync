import '../data/api/api_client.dart';

/// Max REST flush attempts before an outbox row is marked `failed`.
const kOutboxMaxRetries = 10;

/// Whether the next attempt should permanently fail the outbox row.
bool shouldFailOutboxPermanently({
  required int nextRetryCount,
  required bool isPermanentError,
  int maxRetries = kOutboxMaxRetries,
}) {
  return isPermanentError || nextRetryCount >= maxRetries;
}

/// Errors that should not be retried (validation / occupied table / etc.).
bool isPermanentSyncError(Object error) {
  if (error is ApiException) return error.isPermanent;
  return '$error'.toLowerCase().contains('already occupied');
}

/// Outbox statuses that must not be purged as “ghost” local orders.
bool isUnsyncedOutboxStatus(String status) {
  return status == 'pending' || status == 'failed';
}

/// Successful host ack statuses that clear the outbox row.
bool isSuccessfulSyncAck(String? status) {
  return status == 'synced' || status == 'already_synced';
}
