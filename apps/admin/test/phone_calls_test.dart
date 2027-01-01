import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tillsync_admin/data/calls/call_attention.dart';
import 'package:tillsync_admin/data/calls/call_helper.dart';
import 'package:tillsync_admin/data/calls/phone_calls.dart';
import 'package:tillsync_admin/presentation/admin/customers_screen.dart';
import 'package:tillsync_admin/presentation/calls/call_overlay.dart';
import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

class FakeHelper implements CallHelper {
  StreamController<Map<String, dynamic>>? events;
  final sent = <String>[];
  bool installed = true;
  int starts = 0;

  @override
  Future<Stream<Map<String, dynamic>>> start() async {
    starts++;
    if (!installed) throw CallHelperMissing();
    return (events = StreamController()).stream;
  }

  @override
  void send(String cmd, {String? id}) => sent.add('$cmd $id');
  @override
  void stop() {}
  @override
  String? get installScript => 'install.ps1';
  @override
  Future<void> install() async => installed = true;
}

class FakeAttention implements CallAttention {
  bool ringing = false;
  @override
  void startRinging() => ringing = true;
  @override
  void stopRinging() => ringing = false;
}

class FakeApi extends ApiClient {
  final saved = <String, Customer>{};
  final logged = <CallLogEntry>[];
  int logFailures = 0;

  @override
  Future<Customer?> lookupCustomer(String phone) async => saved[phone];
  @override
  Future<Customer> saveCustomer({
    String? id,
    required String name,
    required String phone,
    String? notes,
  }) async =>
      saved[phone] = Customer(id: 'c-$phone', name: name, phone: phone, notes: notes);
  @override
  Future<void> logCall(CallLogEntry call) async {
    if (logFailures-- > 0) throw ApiException('host is restarting');
    logged.add(call);
  }

  @override
  Future<List<Customer>> fetchCustomers({String? query}) async => saved.values.toList();
  @override
  Future<List<CallLogEntry>> fetchCalls() async => logged;
}

void main() {
  late FakeHelper helper;
  late FakeAttention attention;
  late FakeApi api;

  setUp(() {
    helper = FakeHelper();
    attention = FakeAttention();
    api = FakeApi();
  });

  Future<void> pumpApp(WidgetTester tester, {Widget? page, bool dialog = false}) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.view
      ..physicalSize = const Size(1366, 768)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        callHelperProvider.overrideWithValue(helper),
        callAttentionProvider.overrideWithValue(attention),
        apiClientProvider.overrideWithValue(api),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        builder: (_, child) => CallOverlay(child: child!),
        home: Scaffold(body: page ?? const SizedBox()),
      ),
    ));
    await tester.pump();
    if (dialog) {
      unawaited(showDialog<void>(
        context: tester.element(find.byType(Scaffold)),
        barrierDismissible: false,
        builder: (_) => const AlertDialog(title: Text('Finish bill')),
      ));
      await tester.pumpAndSettle();
    }
  }

  Future<void> emit(WidgetTester tester, Map<String, dynamic> event) async {
    helper.events!.add(event);
    await tester.pump();
    await tester.pump();
  }

  Map<String, dynamic> call(String state, {String? number = '+923001234567', String dir = 'incoming'}) => {
        'type': 'call',
        'id': '7',
        'state': state,
        'direction': dir,
        'number': number,
        'muted': false,
        'audio': state == 'incoming' ? 'unknown' : 'pc',
      };

  /// flutter_test insists that the override is cleared inside the test body.
  void windowsTest(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        try {
          await body(tester);
          await tester.pumpWidget(const SizedBox());
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });

  windowsTest('ring, answer, hang up, then save the caller, even over a dialog', (tester) async {
    await pumpApp(tester, dialog: true);
    await emit(tester, {'type': 'hello', 'call_control': true});
    await emit(tester, call('incoming'));
    expect(find.text('+923001234567'), findsOneWidget);
    expect(attention.ringing, isTrue);

    await tester.tap(find.text('Answer'));
    await tester.pump();
    expect(helper.sent, ['answer 7']);
    expect(attention.ringing, isFalse);

    await emit(tester, call('talking'));
    await tester.tap(find.text('Mute'));
    await tester.tap(find.text('End call'));
    expect(helper.sent, ['answer 7', 'mute 7', 'end 7']);

    await emit(tester, call('ended'));
    expect(api.logged.single.outcome, CallOutcome.answered);
    expect(find.text('Who was that?'), findsOneWidget);

    await tester.tap(find.text('Save customer'));
    await tester.pump();
    expect(find.text('Enter a name'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Ayesha');
    await tester.tap(find.text('Save customer'));
    await tester.pump();
    await tester.pump();
    expect(api.saved['+923001234567']!.name, 'Ayesha');
    expect(find.text('Who was that?'), findsNothing);
    expect(find.text('Finish bill'), findsOneWidget);
  });

  windowsTest('a saved caller shows by name and is not asked for again', (tester) async {
    await api.saveCustomer(name: 'Ayesha', phone: '+923001234567', notes: 'House 12');
    await pumpApp(tester);
    await emit(tester, call('incoming'));
    expect(find.text('Ayesha'), findsOneWidget);
    expect(find.text('House 12'), findsOneWidget);
    await emit(tester, call('talking'));
    await emit(tester, call('ended'));
    expect(find.text('Who was that?'), findsNothing);
  });

  windowsTest('missed and declined calls are logged without a question', (tester) async {
    await pumpApp(tester);
    await emit(tester, call('incoming'));
    await emit(tester, call('ended'));
    await emit(tester, call('incoming'));
    await tester.tap(find.text('Decline'));
    await emit(tester, call('ended'));
    expect(api.logged.map((c) => c.outcome), [CallOutcome.missed, CallOutcome.declined]);
    expect(attention.ringing, isFalse);
    expect(find.text('Who was that?'), findsNothing);
  });

  windowsTest('calls made from the phone are ignored', (tester) async {
    await pumpApp(tester);
    await emit(tester, call('dialing', dir: 'outgoing'));
    await emit(tester, call('talking', dir: 'outgoing'));
    expect(find.text('End call'), findsNothing);
    await emit(tester, call('ended', dir: 'outgoing'));
    expect(api.logged, isEmpty);
  });

  windowsTest('Windows 10: no buttons, and the number is typed in afterwards', (tester) async {
    await pumpApp(tester);
    await emit(tester, {'type': 'hello', 'call_control': false});
    await emit(tester, call('incoming', number: null));
    expect(find.text('Answer'), findsNothing);
    expect(find.textContaining('Answer on the phone'), findsOneWidget);
    await emit(tester, call('talking', number: null));
    await emit(tester, call('ended', number: null));
    await tester.enterText(find.byType(TextField).first, 'Bilal');
    await tester.enterText(find.byType(TextField).last, '03451234567');
    await tester.tap(find.text('Save customer'));
    await tester.pump();
    expect(api.saved['03451234567']!.name, 'Bilal');
  });

  windowsTest('a call is still logged when the host is briefly down', (tester) async {
    api.logFailures = 2;
    await pumpApp(tester);
    await emit(tester, call('incoming'));
    await emit(tester, call('ended'));
    expect(api.logged, isEmpty);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 5));
    expect(api.logged, hasLength(1));
  });

  windowsTest('a crashed helper ends its call and is started again', (tester) async {
    await pumpApp(tester);
    await emit(tester, call('incoming'));
    await helper.events!.close();
    await tester.pump();
    expect(find.text('Answer'), findsNothing);
    expect(attention.ringing, isFalse);
    await tester.pump(const Duration(seconds: 5));
    expect(helper.starts, 2);
  });

  windowsTest('the phone setup tab installs the helper', (tester) async {
    helper.installed = false;
    await pumpApp(tester, page: const CustomersScreen());
    await tester.pump();
    await tester.tap(find.text('Phone setup'));
    await tester.pump();
    expect(find.text('Not set up'), findsOneWidget);
    await tester.tap(find.text('Install phone calls'));
    await tester.pump();
    await tester.pump();
    await emit(tester, {'type': 'status', 'state': 'connected', 'phone': 'Galaxy A15'});
    expect(find.text('Connected'), findsOneWidget);
    expect(find.textContaining('Galaxy A15'), findsOneWidget);
  });
}
