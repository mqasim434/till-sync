import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

import '../../data/calls/phone_calls.dart';
import '../calls/call_overlay.dart' show formatTalkTime;

enum _Tab { customers, calls, phone }

class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key, this.query = ''});

  final String query;

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  _Tab _tab = _Tab.customers;
  List<Customer> _customers = const [];
  List<CallLogEntry> _calls = const [];
  String? _error;
  bool _loading = true;

  /// Typing quickly sends several searches; only the newest may fill the table.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CustomersScreen old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    final api = ref.read(apiClientProvider);
    try {
      final (customers, calls) = await (
        api.fetchCustomers(query: widget.query.trim()),
        api.fetchCalls(),
      ).wait;
      if (!mounted || request != _request) return;
      setState(() {
        _customers = customers;
        _calls = calls;
        _error = null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = 'Could not load customers from the host.';
        _loading = false;
      });
    }
  }

  Future<void> _edit({Customer? customer, String? phone}) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _CustomerDialog(customer: customer, phone: phone),
    );
    if (changed == true && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(phoneCallsProvider.select((s) => s.revision), (_, __) => _load());
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TsSpace.windowPadH,
        vertical: TsSpace.windowPadV,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SegmentedTabs<_Tab>(
                values: _Tab.values,
                labels: const ['Customers', 'Recent calls', 'Phone setup'],
                selected: _tab,
                onChanged: (t) => setState(() => _tab = t),
              ),
              const Spacer(),
              if (_tab == _Tab.customers)
                TillButton(
                  label: 'Add customer',
                  icon: LucideIcons.plus,
                  onPressed: () => _edit(),
                ),
            ],
          ),
          const SizedBox(height: TsSpace.s16),
          if (_error != null && _tab != _Tab.phone) ...[
            Text(_error!, style: TsText.body.copyWith(color: TsColors.danger)),
            const SizedBox(height: TsSpace.s12),
          ],
          Expanded(
            child: switch (_tab) {
              _Tab.phone => const _PhoneSetup(),
              _ when _loading => const Center(child: CircularProgressIndicator()),
              _Tab.customers => _customerTable(),
              _Tab.calls => _callTable(),
            },
          ),
        ],
      ),
    );
  }

  Widget _customerTable() => DataTableCard(
        columns: const [
          DataTableColumn(label: 'Name', flex: 3),
          DataTableColumn(label: 'Phone', flex: 2),
          DataTableColumn(label: 'Notes', flex: 4),
        ],
        emptyMessage: widget.query.trim().isEmpty
            ? 'No customers yet. They are added when you save a caller.'
            : 'No customer matches that search.',
        rows: [
          for (final c in _customers)
            DataTableRowData(
              id: c.id,
              onTap: () => _edit(customer: c),
              cells: [
                DataTableCellData(primary: c.name),
                DataTableCellData(primary: c.phone),
                DataTableCellData(primary: c.notes ?? ''),
              ],
            ),
        ],
      );

  Widget _callTable() {
    final q = widget.query.trim().toLowerCase();
    final rows = _calls.where(
      (c) =>
          q.isEmpty ||
          (c.customerName ?? '').toLowerCase().contains(q) ||
          (c.phone ?? '').contains(q),
    );
    return DataTableCard(
      columns: const [
        DataTableColumn(label: 'Caller', flex: 4),
        DataTableColumn(label: 'Result', flex: 2),
        DataTableColumn(label: 'Time', flex: 2),
      ],
      emptyMessage: 'No calls yet.',
      rows: [
        for (final c in rows)
          DataTableRowData(
            id: c.id,
            onTap: c.customerId == null && c.phone != null ? () => _edit(phone: c.phone) : null,
            cells: [
              DataTableCellData(
                primary: c.customerName ?? c.phone ?? 'Unknown number',
                secondary: c.customerName != null
                    ? c.phone
                    : c.phone != null
                        ? 'Click to save as a customer'
                        : null,
              ),
              DataTableCellData(
                primary: switch (c.outcome) {
                  CallOutcome.answered => 'Answered',
                  CallOutcome.missed => 'Missed',
                  CallOutcome.declined => 'Declined',
                },
                secondary: c.talkTime == null ? null : formatTalkTime(c.talkTime!),
              ),
              DataTableCellData(
                primary: DateFormat('h:mm a').format(c.startedAt),
                secondary: DateFormat('d MMM yyyy').format(c.startedAt),
              ),
            ],
          ),
      ],
    );
  }
}

class _CustomerDialog extends ConsumerStatefulWidget {
  const _CustomerDialog({this.customer, this.phone});

  final Customer? customer;
  final String? phone;

  @override
  ConsumerState<_CustomerDialog> createState() => _CustomerDialogState();
}

class _CustomerDialogState extends ConsumerState<_CustomerDialog> {
  late final _name = TextEditingController(text: widget.customer?.name);
  late final _phone = TextEditingController(text: widget.customer?.phone ?? widget.phone);
  late final _notes = TextEditingController(text: widget.customer?.notes);
  bool _confirmDelete = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(ApiClient api) action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(ref.read(apiClientProvider));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ApiException ? e.message : 'That did not work. Check the host connection.';
      });
    }
  }

  void _save() {
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    if (name.isEmpty || phone.isEmpty) {
      setState(() => _error = name.isEmpty ? 'Enter a name' : 'Enter a phone number');
      return;
    }
    _run((api) => api.saveCustomer(
          id: widget.customer?.id,
          name: name,
          phone: phone,
          notes: _notes.text.trim(),
        ));
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.customer;
    return AlertDialog(
      title: Text(existing == null ? 'Add customer' : 'Edit customer', style: TsText.h2),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TillTextField(
              label: 'Name',
              controller: _name,
              maxLength: ValidationLimits.customerName,
            ),
            const SizedBox(height: TsSpace.s12),
            TillTextField(
              label: 'Phone number',
              controller: _phone,
              keyboardType: TextInputType.phone,
              maxLength: ValidationLimits.customerPhone,
            ),
            const SizedBox(height: TsSpace.s12),
            TillTextField(
              label: 'Notes',
              hint: 'Address, usual order…',
              controller: _notes,
              maxLines: 3,
              maxLength: ValidationLimits.customerNotes,
            ),
            if (_error != null) ...[
              const SizedBox(height: TsSpace.s12),
              Text(_error!, style: TsText.caption.copyWith(color: TsColors.danger)),
            ],
          ],
        ),
      ),
      actions: [
        if (existing != null)
          TillButton(
            label: _confirmDelete ? 'Really delete?' : 'Delete',
            variant: TillButtonVariant.danger,
            onPressed: _busy
                ? null
                : _confirmDelete
                    ? () => _run((api) => api.deleteCustomer(existing.id))
                    : () => setState(() => _confirmDelete = true),
          ),
        TillButton(
          label: 'Cancel',
          variant: TillButtonVariant.secondary,
          onPressed: () => Navigator.pop(context, false),
        ),
        TillButton(label: 'Save', onPressed: _busy ? null : _save),
      ],
    );
  }
}

class _PhoneSetup extends ConsumerStatefulWidget {
  const _PhoneSetup();

  @override
  ConsumerState<_PhoneSetup> createState() => _PhoneSetupState();
}

class _PhoneSetupState extends ConsumerState<_PhoneSetup> {
  bool _installing = false;
  String? _error;

  Future<void> _install() async {
    setState(() {
      _installing = true;
      _error = null;
    });
    try {
      await ref.read(phoneCallsProvider.notifier).install();
    } catch (e) {
      if (mounted) setState(() => _error = e is StateError ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  static (String, StatusPillTone, String) _describe(PhoneCallsState s) {
    final phone = s.phoneName ?? 'the phone';
    return switch (s.link) {
      PhoneLink.unsupported => (
          'Not available',
          StatusPillTone.gray,
          'Phone calls work on the Windows counter PC only.',
        ),
      PhoneLink.notInstalled => (
          'Not set up',
          StatusPillTone.amber,
          'Install phone calls on this PC once. Windows will ask for permission.',
        ),
      PhoneLink.starting => ('Starting', StatusPillTone.blue, 'Connecting to the phone…'),
      PhoneLink.noPhone => (
          'No phone',
          StatusPillTone.amber,
          'Turn on Bluetooth on this PC and the phone, then pair them in Windows Settings, Bluetooth & devices.',
        ),
      PhoneLink.denied => (
          'Blocked',
          StatusPillTone.red,
          'Windows did not allow access to $phone. Allow phone calls in Windows Settings, Privacy & security, Phone calls. '
              'If Phone Link is connected to this phone, remove it there, then pair the phone again.',
        ),
      PhoneLink.notRegistered => (
          'Blocked',
          StatusPillTone.red,
          'Windows did not let TillSync handle calls from $phone. Allow phone calls in Windows Settings, Privacy & security, '
              'Phone calls, and disconnect Phone Link from this phone.',
        ),
      PhoneLink.disconnected => (
          'Out of reach',
          StatusPillTone.amber,
          'Cannot reach $phone. Keep it near this PC with Bluetooth on, and allow Calls for this PC in the phone\'s Bluetooth settings.',
        ),
      PhoneLink.connected => (
          'Connected',
          StatusPillTone.green,
          s.callControl
              ? 'Calls to $phone ring here. Sound uses the default Windows speaker and microphone.'
              : 'Calls to $phone show here. On Windows 10 you answer on the phone, and type the number in afterwards.',
        ),
      PhoneLink.busy => ('In use', StatusPillTone.amber, 'Another TillSync window is handling calls.'),
      PhoneLink.error => (
          'Problem',
          StatusPillTone.red,
          'Windows reported a problem. TillSync keeps trying.',
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(phoneCallsProvider);
    final calls = ref.read(phoneCallsProvider.notifier);
    final (label, tone, text) = _describe(state);
    final canInstall = calls.canInstall;
    final missing = state.link == PhoneLink.notInstalled;
    return SingleChildScrollView(
      child: TillCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(child: Text('Phone calls on this PC', style: TsText.h2)),
                StatusPill(label: label, tone: tone),
              ],
            ),
            const SizedBox(height: TsSpace.s8),
            Text(text, style: TsText.body),
            if (state.detail != null) ...[
              const SizedBox(height: TsSpace.s4),
              SelectableText(state.detail!, style: TsText.caption),
            ],
            if (missing && !canInstall) ...[
              const SizedBox(height: TsSpace.s4),
              const Text(
                'This copy of TillSync was built without the phone call installer.',
                style: TsText.caption,
              ),
            ],
            if (state.phones.length > 1) ...[
              const SizedBox(height: TsSpace.s16),
              const Text('Use calls from', style: TsText.label),
              const SizedBox(height: TsSpace.s6),
              SegmentedTabs<String?>(
                values: [for (final p in state.phones) p.id],
                labels: [for (final p in state.phones) p.name],
                selected: state.selectedPhoneId,
                onChanged: (id) => calls.selectPhone(id!),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: TsSpace.s12),
              Text(_error!, style: TsText.caption.copyWith(color: TsColors.danger)),
            ],
            const SizedBox(height: TsSpace.s16),
            Row(
              children: [
                if (canInstall)
                  TillButton(
                    label: _installing
                        ? 'Installing…'
                        : missing
                            ? 'Install phone calls'
                            : 'Reinstall',
                    variant: missing ? TillButtonVariant.primary : TillButtonVariant.secondary,
                    onPressed: _installing ? null : _install,
                  ),
                if (canInstall && !missing) const SizedBox(width: TsSpace.s12),
                if (!missing && state.link != PhoneLink.unsupported)
                  TillButton(
                    label: 'Check again',
                    variant: TillButtonVariant.secondary,
                    onPressed: calls.retry,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
