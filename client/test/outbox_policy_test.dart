import 'package:flutter_test/flutter_test.dart';
import 'package:tillsync_client/data/api/api_client.dart';
import 'package:tillsync_client/domain/outbox_policy.dart';

void main() {
  group('shouldFailOutboxPermanently', () {
    test('fails immediately on permanent errors', () {
      expect(
        shouldFailOutboxPermanently(nextRetryCount: 1, isPermanentError: true),
        isTrue,
      );
    });

    test('retries until max, then fails', () {
      expect(
        shouldFailOutboxPermanently(
          nextRetryCount: kOutboxMaxRetries - 1,
          isPermanentError: false,
        ),
        isFalse,
      );
      expect(
        shouldFailOutboxPermanently(
          nextRetryCount: kOutboxMaxRetries,
          isPermanentError: false,
        ),
        isTrue,
      );
    });
  });

  group('isPermanentSyncError', () {
    test('treats 400/409/422 ApiException as permanent', () {
      expect(isPermanentSyncError(ApiException('nope', statusCode: 400)), isTrue);
      expect(isPermanentSyncError(ApiException('nope', statusCode: 409)), isTrue);
      expect(isPermanentSyncError(ApiException('nope', statusCode: 422)), isTrue);
      expect(isPermanentSyncError(ApiException('temp', statusCode: 500)), isFalse);
    });

    test('treats already-occupied messages as permanent', () {
      expect(
        isPermanentSyncError(StateError('Table 12 is already occupied')),
        isTrue,
      );
      expect(isPermanentSyncError(ApiException('Table already occupied')), isTrue);
    });
  });

  group('ack / unsynced helpers', () {
    test('successful ack statuses', () {
      expect(isSuccessfulSyncAck('synced'), isTrue);
      expect(isSuccessfulSyncAck('already_synced'), isTrue);
      expect(isSuccessfulSyncAck('error'), isFalse);
      expect(isSuccessfulSyncAck(null), isFalse);
    });

    test('unsynced statuses for ghost purge protection', () {
      expect(isUnsyncedOutboxStatus('pending'), isTrue);
      expect(isUnsyncedOutboxStatus('failed'), isTrue);
      expect(isUnsyncedOutboxStatus('synced'), isFalse);
    });
  });
}
