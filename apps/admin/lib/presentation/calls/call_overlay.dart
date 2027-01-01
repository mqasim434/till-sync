import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

import '../../data/calls/phone_calls.dart';

/// Shows phone calls in the top right corner, above whatever the admin is doing.
class CallOverlay extends StatefulWidget {
  const CallOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<CallOverlay> createState() => _CallOverlayState();
}

class _CallOverlayState extends State<CallOverlay> {
  // Text fields need an Overlay, and the navigator's own one is below us.
  late final _entry = OverlayEntry(builder: (_) => const _CallCards());

  @override
  void dispose() {
    _entry
      ..remove()
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          Overlay(initialEntries: [_entry]),
        ],
      );
}

class _CallCards extends ConsumerWidget {
  const _CallCards();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(phoneCallsProvider);
    if (state.calls.isEmpty && state.toName.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.topRight,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            TsSpace.s24,
            TsSize.menuBarHeight + TsSpace.s16,
            TsSpace.s24,
            TsSpace.s24,
          ),
          child: SizedBox(
            width: 380,
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final call in state.calls)
                    Padding(
                      key: ValueKey('call-${call.logId}'),
                      padding: const EdgeInsets.only(bottom: TsSpace.s12),
                      child: _LiveCallCard(call: call, state: state),
                    ),
                  for (final call in state.toName)
                    Padding(
                      key: ValueKey('name-${call.logId}'),
                      padding: const EdgeInsets.only(bottom: TsSpace.s12),
                      child: _NameCallerCard(call: call),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveCallCard extends ConsumerWidget {
  const _LiveCallCard({required this.call, required this.state});

  final LiveCall call;
  final PhoneCallsState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final calls = ref.read(phoneCallsProvider.notifier);
    final onPhone = call.audioOnPc == false;
    return TillCard(
      selected: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: call.ringing
                    ? const Text('Incoming call', style: TsText.label)
                    : _TalkTime(since: call.answeredAt!, held: call.held),
              ),
              if (call.customer != null)
                const StatusPill(label: 'Saved customer', tone: StatusPillTone.green),
            ],
          ),
          const SizedBox(height: TsSpace.s6),
          Text(call.title, style: TsText.h1, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (call.number != null && call.number != call.title)
            Text(call.number!, style: TsText.body),
          if (call.customer?.notes case final notes?) ...[
            const SizedBox(height: TsSpace.s4),
            Text(notes, style: TsText.caption, maxLines: 3, overflow: TextOverflow.ellipsis),
          ],
          const SizedBox(height: TsSpace.s16),
          if (!state.callControl)
            Text(
              call.ringing
                  ? 'Answer on the phone. Windows 10 does not show the number here.'
                  : 'Hang up on the phone when you are done.',
              style: TsText.body,
            )
          else if (call.ringing)
            Row(
              children: [
                Expanded(
                  child: TillButton(
                    label: 'Decline',
                    icon: LucideIcons.phoneOff,
                    variant: TillButtonVariant.danger,
                    height: TsSize.buttonPrimaryMin,
                    expanded: true,
                    onPressed: () => calls.decline(call),
                  ),
                ),
                const SizedBox(width: TsSpace.s12),
                Expanded(
                  child: TillButton(
                    label: 'Answer',
                    icon: LucideIcons.phone,
                    height: TsSize.buttonPrimaryMin,
                    expanded: true,
                    onPressed: () => calls.answer(call),
                  ),
                ),
              ],
            )
          else ...[
            if (onPhone) ...[
              const Text('The sound is on the phone.', style: TsText.caption),
              const SizedBox(height: TsSpace.s8),
            ],
            Row(
              children: [
                Expanded(
                  child: TillButton(
                    label: call.muted ? 'Unmute' : 'Mute',
                    icon: call.muted ? LucideIcons.micOff : LucideIcons.mic,
                    variant: TillButtonVariant.secondary,
                    expanded: true,
                    onPressed: () => calls.setMuted(call, !call.muted),
                  ),
                ),
                const SizedBox(width: TsSpace.s8),
                Expanded(
                  child: TillButton(
                    label: onPhone ? 'Use PC' : 'Use phone',
                    icon: onPhone ? LucideIcons.monitor : LucideIcons.smartphone,
                    variant: TillButtonVariant.secondary,
                    expanded: true,
                    onPressed: () => calls.setAudioOnPc(call, onPhone),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TsSpace.s8),
            TillButton(
              label: 'End call',
              icon: LucideIcons.phoneOff,
              variant: TillButtonVariant.danger,
              expanded: true,
              onPressed: () => calls.hangUp(call),
            ),
          ],
          if (state.error != null) ...[
            const SizedBox(height: TsSpace.s10),
            Text(state.error!, style: TsText.caption.copyWith(color: TsColors.danger)),
          ],
        ],
      ),
    );
  }
}

class _TalkTime extends StatefulWidget {
  const _TalkTime({required this.since, required this.held});

  final DateTime since;
  final bool held;

  @override
  State<_TalkTime> createState() => _TalkTimeState();
}

class _TalkTimeState extends State<_TalkTime> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
        '${widget.held ? 'On hold' : 'In call'} ${formatTalkTime(DateTime.now().difference(widget.since))}',
        style: TsText.label,
      );
}

String formatTalkTime(Duration d) {
  final minutes = d.inMinutes;
  final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

/// Asks who just called. Deliberately not modal: the admin may be mid-order.
class _NameCallerCard extends ConsumerStatefulWidget {
  const _NameCallerCard({required this.call});

  final LiveCall call;

  @override
  ConsumerState<_NameCallerCard> createState() => _NameCallerCardState();
}

class _NameCallerCardState extends ConsumerState<_NameCallerCard> {
  late final _name = TextEditingController(text: widget.call.contactName ?? '');
  late final _phone = TextEditingController(text: widget.call.number ?? '');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    if (name.isEmpty || phone.isEmpty) {
      setState(() => _error = name.isEmpty ? 'Enter a name' : 'Enter the phone number');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(phoneCallsProvider.notifier)
          .saveCaller(widget.call, name: name, phone: phone);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is ApiException ? e.message : 'Could not save: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final number = widget.call.number;
    return TillCard(
      selected: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Who was that?', style: TsText.h2),
          const SizedBox(height: TsSpace.s4),
          Text(
            number == null ? 'Save the caller as a customer.' : 'Save $number as a customer.',
            style: TsText.caption,
          ),
          const SizedBox(height: TsSpace.s14),
          TillTextField(
            label: 'Customer name',
            controller: _name,
            maxLength: ValidationLimits.customerName,
          ),
          if (number == null) ...[
            const SizedBox(height: TsSpace.s12),
            TillTextField(
              label: 'Phone number',
              controller: _phone,
              keyboardType: TextInputType.phone,
              maxLength: ValidationLimits.customerPhone,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: TsSpace.s8),
            Text(_error!, style: TsText.caption.copyWith(color: TsColors.danger)),
          ],
          const SizedBox(height: TsSpace.s16),
          Row(
            children: [
              Expanded(
                child: TillButton(
                  label: 'Skip',
                  variant: TillButtonVariant.secondary,
                  expanded: true,
                  onPressed: () =>
                      ref.read(phoneCallsProvider.notifier).skipNaming(widget.call),
                ),
              ),
              const SizedBox(width: TsSpace.s12),
              Expanded(
                child: TillButton(
                  label: _saving ? 'Saving…' : 'Save customer',
                  expanded: true,
                  onPressed: _saving ? null : _save,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
