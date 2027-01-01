@TestOn('windows')
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tillsync_admin/data/calls/call_helper.dart';

/// Talks to the real installed Windows package. CI sets the variable after
/// installing it; there is no phone there, so this covers everything up to Bluetooth.
void main() {
  final live = Platform.environment['TILLSYNC_LIVE_CALL_HELPER'] == '1';

  test('starts through its alias, reports, and exits with TillSync', () async {
    final helper = WindowsCallHelper();
    final seen = <Map<String, dynamic>>[];
    final reported = Completer<void>();
    final exited = Completer<void>();
    (await helper.start()).listen(
      (event) {
        // ignore: avoid_print
        print(event);
        seen.add(event);
        if (event['type'] == 'status' && event['state'] != 'starting' && !reported.isCompleted) {
          reported.complete();
        }
      },
      onDone: exited.complete,
    );

    await reported.future.timeout(const Duration(seconds: 30));
    expect(seen.first['type'], 'hello');
    expect(seen.first['call_control'], isTrue);
    expect(seen.last['state'], isNot('busy'));

    helper.stop();
    await exited.future.timeout(const Duration(seconds: 10));
  }, skip: live ? false : 'needs the installed Windows package');
}
