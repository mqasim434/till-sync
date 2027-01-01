import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tillsync_core/tillsync_core.dart';
import 'package:uuid/uuid.dart';

import 'call_attention.dart';
import 'call_helper.dart';

enum PhoneLink {
  /// Not a Windows PC.
  unsupported,

  /// The Windows package still has to be installed.
  notInstalled,
  starting,
  noPhone,
  denied,
  notRegistered,
  disconnected,
  connected,
  busy,
  error,
}

class PairedPhone {
  const PairedPhone(this.id, this.name);
  final String id;
  final String name;
}

/// An incoming call that is ringing or in progress.
class LiveCall {
  const LiveCall({
    required this.id,
    required this.logId,
    required this.ringing,
    required this.startedAt,
    this.number,
    this.contactName,
    this.customer,
    this.answeredAt,
    this.held = false,
    this.muted = false,
    this.audioOnPc,
    this.declined = false,
  });

  /// The helper's id for commands; [logId] identifies the call on the host.
  final String id;
  final String logId;
  final bool ringing;
  final DateTime startedAt;
  final String? number;

  /// Name from the phone's own contacts.
  final String? contactName;
  final Customer? customer;
  final DateTime? answeredAt;
  final bool held;
  final bool muted;

  /// Null when Windows does not say.
  final bool? audioOnPc;
  final bool declined;

  String get title => customer?.name ?? contactName ?? number ?? 'Unknown number';

  LiveCall copyWith({
    bool? ringing,
    String? number,
    String? contactName,
    Customer? customer,
    DateTime? answeredAt,
    bool? held,
    bool? muted,
    bool? audioOnPc,
    bool? declined,
  }) =>
      LiveCall(
        id: id,
        logId: logId,
        startedAt: startedAt,
        ringing: ringing ?? this.ringing,
        number: number ?? this.number,
        contactName: contactName ?? this.contactName,
        customer: customer ?? this.customer,
        answeredAt: answeredAt ?? this.answeredAt,
        held: held ?? this.held,
        muted: muted ?? this.muted,
        audioOnPc: audioOnPc ?? this.audioOnPc,
        declined: declined ?? this.declined,
      );
}

class PhoneCallsState {
  const PhoneCallsState({
    this.link = PhoneLink.unsupported,
    this.detail,
    this.phoneName,
    this.callControl = true,
    this.phones = const [],
    this.selectedPhoneId,
    this.calls = const [],
    this.toName = const [],
    this.error,
    this.revision = 0,
  });

  final PhoneLink link;
  final String? detail;
  final String? phoneName;

  /// False on Windows 10, where calls are answered on the phone itself.
  final bool callControl;
  final List<PairedPhone> phones;
  final String? selectedPhoneId;
  final List<LiveCall> calls;

  /// Finished calls waiting for the admin to enter who it was.
  final List<LiveCall> toName;

  /// Last call button that did not work.
  final String? error;

  /// Bumps when customers or the call history changed on the host.
  final int revision;

  PhoneCallsState copyWith({
    PhoneLink? link,
    String? Function()? detail,
    String? phoneName,
    bool? callControl,
    List<PairedPhone>? phones,
    String? Function()? selectedPhoneId,
    List<LiveCall>? calls,
    List<LiveCall>? toName,
    String? Function()? error,
    int? revision,
  }) =>
      PhoneCallsState(
        link: link ?? this.link,
        detail: detail == null ? this.detail : detail(),
        phoneName: phoneName ?? this.phoneName,
        callControl: callControl ?? this.callControl,
        phones: phones ?? this.phones,
        selectedPhoneId: selectedPhoneId == null ? this.selectedPhoneId : selectedPhoneId(),
        calls: calls ?? this.calls,
        toName: toName ?? this.toName,
        error: error == null ? this.error : error(),
        revision: revision ?? this.revision,
      );
}

final callHelperProvider = Provider<CallHelper>((ref) => WindowsCallHelper());

final callAttentionProvider = Provider<CallAttention>((ref) => DesktopCallAttention());

/// Lives while an admin is signed in, so calls only reach the counter then.
final phoneCallsProvider =
    NotifierProvider.autoDispose<PhoneCallsNotifier, PhoneCallsState>(PhoneCallsNotifier.new);

class PhoneCallsNotifier extends AutoDisposeNotifier<PhoneCallsState> {
  static const _logRetries = [Duration(seconds: 2), Duration(seconds: 5), Duration(seconds: 15)];
  static const _maxRestartDelay = Duration(seconds: 60);

  StreamSubscription<Map<String, dynamic>>? _events;
  Timer? _restart;
  Duration _restartDelay = const Duration(seconds: 5);
  bool _disposed = false;

  late CallHelper _helper;
  late CallAttention _attention;
  late ApiClient _api;

  @override
  PhoneCallsState build() {
    _disposed = false;
    _helper = ref.watch(callHelperProvider);
    _attention = ref.watch(callAttentionProvider);
    _api = ref.watch(apiClientProvider);
    ref.onDispose(() {
      _disposed = true;
      _restart?.cancel();
      unawaited(_events?.cancel());
      _helper.stop();
      _attention.stopRinging();
    });
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) {
      return const PhoneCallsState();
    }
    scheduleMicrotask(_start);
    return const PhoneCallsState(link: PhoneLink.starting);
  }

  Future<void> _start() async {
    _restart?.cancel();
    if (_disposed) return;
    try {
      final events = await _helper.start();
      if (_disposed) {
        _helper.stop();
        return;
      }
      _events = events.listen(_onEvent, onDone: _onHelperExit, onError: (Object _) {});
    } on CallHelperMissing {
      if (!_disposed) state = state.copyWith(link: PhoneLink.notInstalled, detail: () => null);
    }
  }

  void _onHelperExit() {
    if (_disposed) return;
    for (final call in [...state.calls]) {
      _finish(call);
    }
    if (state.link != PhoneLink.busy) {
      state = state.copyWith(
        link: PhoneLink.error,
        detail: () => 'The phone connection stopped. Trying again shortly.',
      );
    }
    _restart = Timer(_restartDelay, _start);
    final next = _restartDelay * 2;
    _restartDelay = next > _maxRestartDelay ? _maxRestartDelay : next;
  }

  void _onEvent(Map<String, dynamic> e) {
    switch (e['type']) {
      case 'hello':
        state = state.copyWith(callControl: e['call_control'] == true);
      case 'status':
        final link = switch (e['state']) {
          'connected' => PhoneLink.connected,
          'disconnected' => PhoneLink.disconnected,
          'no_phone' => PhoneLink.noPhone,
          'denied' => PhoneLink.denied,
          'not_registered' => PhoneLink.notRegistered,
          'busy' => PhoneLink.busy,
          'starting' => PhoneLink.starting,
          _ => PhoneLink.error,
        };
        if (link == PhoneLink.connected) _restartDelay = const Duration(seconds: 5);
        state = state.copyWith(
          link: link,
          detail: () => e['detail'] as String?,
          phoneName: e['phone'] as String?,
        );
      case 'devices':
        state = state.copyWith(
          phones: [
            for (final d in (e['devices'] as List<dynamic>? ?? []).whereType<Map<dynamic, dynamic>>())
              PairedPhone(d['id'] as String, d['name'] as String? ?? 'Phone'),
          ],
          selectedPhoneId: () => e['selected'] as String?,
        );
      case 'call':
        _onCall(e);
      case 'failed':
        state = state.copyWith(error: () => e['detail'] as String?);
    }
  }

  void _onCall(Map<String, dynamic> e) {
    final id = e['id'] as String;
    final phase = e['state'] as String;
    final known = state.calls.where((c) => c.id == id).firstOrNull;
    if (phase == 'ended') {
      if (known != null) _finish(known);
      return;
    }
    final ringing = phase == 'incoming';
    // Calls the restaurant makes itself are left to the phone.
    if (known == null && !ringing && e['direction'] != 'incoming') return;

    final now = DateTime.now();
    final before = known ??
        LiveCall(id: id, logId: const Uuid().v4(), ringing: ringing, startedAt: now);
    final number = e['number'] as String?;
    final call = before.copyWith(
      ringing: ringing,
      number: number,
      contactName: e['name'] as String?,
      answeredAt: ringing ? null : (before.answeredAt ?? now),
      held: phase == 'held',
      muted: e['muted'] == true,
      audioOnPc: switch (e['audio']) { 'pc' => true, 'phone' => false, _ => null },
    );
    state = state.copyWith(
      calls: known == null
          ? [...state.calls, call]
          : [for (final c in state.calls) c.id == id ? call : c],
      error: known == null || known.ringing != ringing ? () => null : null,
    );
    if (number != null && before.number != number) unawaited(_lookup(id, number));
    _updateRinging();
  }

  Future<void> _lookup(String id, String number) async {
    try {
      final customer = await _api.lookupCustomer(number);
      if (_disposed || customer == null) return;
      state = state.copyWith(
        calls: [for (final c in state.calls) c.id == id ? c.copyWith(customer: customer) : c],
        // A very short call can end before the answer arrives.
        toName: state.toName.where((c) => c.id != id).toList(),
      );
    } catch (e) {
      debugPrint('[TillSync] customer lookup failed: $e');
    }
  }

  void _finish(LiveCall call) {
    final answered = call.answeredAt != null;
    final askName = answered &&
        call.customer == null &&
        // A withheld number cannot be saved; Windows 10 never knows it, so ask there.
        (call.number != null || !state.callControl);
    state = state.copyWith(
      calls: state.calls.where((c) => c.id != call.id).toList(),
      toName: askName ? [...state.toName, call] : null,
      error: () => null,
    );
    _updateRinging();
    unawaited(_log(CallLogEntry(
      id: call.logId,
      phone: call.number,
      outcome: answered
          ? CallOutcome.answered
          : call.declined
              ? CallOutcome.declined
              : CallOutcome.missed,
      startedAt: call.startedAt,
      answeredAt: call.answeredAt,
      endedAt: DateTime.now(),
    )));
  }

  Future<void> _log(CallLogEntry entry) async {
    for (var attempt = 0;; attempt++) {
      try {
        await _api.logCall(entry);
        break;
      } catch (e) {
        if (attempt >= _logRetries.length) {
          debugPrint('[TillSync] call was not logged: $e');
          return;
        }
        await Future<void>.delayed(_logRetries[attempt]);
      }
    }
    _bumpRevision();
  }

  void _bumpRevision() {
    if (!_disposed) state = state.copyWith(revision: state.revision + 1);
  }

  void _updateRinging() {
    if (state.calls.any((c) => c.ringing && !c.declined)) {
      _attention.startRinging();
    } else {
      _attention.stopRinging();
    }
  }

  void _command(String cmd, LiveCall call) {
    state = state.copyWith(error: () => null);
    _helper.send(cmd, id: call.id);
  }

  void answer(LiveCall call) {
    _attention.stopRinging();
    _command('answer', call);
  }

  void decline(LiveCall call) {
    state = state.copyWith(
      calls: [for (final c in state.calls) c.id == call.id ? c.copyWith(declined: true) : c],
    );
    _updateRinging();
    _command('decline', call);
  }

  void hangUp(LiveCall call) => _command('end', call);

  void setMuted(LiveCall call, bool muted) => _command(muted ? 'mute' : 'unmute', call);

  void setAudioOnPc(LiveCall call, bool onPc) =>
      _command(onPc ? 'audio_pc' : 'audio_phone', call);

  /// Throws [ApiException] so the card can show why it was not saved.
  Future<void> saveCaller(LiveCall call, {required String name, required String phone}) async {
    await _api.saveCustomer(name: name, phone: phone);
    if (_disposed) return;
    skipNaming(call);
    _bumpRevision();
  }

  void skipNaming(LiveCall call) {
    state = state.copyWith(toName: state.toName.where((c) => c.logId != call.logId).toList());
  }

  void selectPhone(String id) {
    state = state.copyWith(selectedPhoneId: () => id);
    _helper.send('select', id: id);
  }

  void retry() => _helper.send('retry');

  bool get canInstall => _helper.installScript != null;

  /// Installs or updates the Windows package, then connects.
  Future<void> install() async {
    _restart?.cancel();
    await _events?.cancel();
    _helper.stop();
    try {
      await _helper.install();
    } finally {
      if (!_disposed) {
        state = state.copyWith(link: PhoneLink.starting, detail: () => null);
        unawaited(_start());
      }
    }
  }
}
