import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/api/api_client.dart';
import '../../data/biometrics/fingerprint_scanner.dart';
import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';

class StaffManagementScreen extends ConsumerStatefulWidget {
  const StaffManagementScreen({super.key});

  @override
  ConsumerState<StaffManagementScreen> createState() => _StaffManagementScreenState();
}

class _StaffManagementScreenState extends ConsumerState<StaffManagementScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  List<Employee> _employees = const [];
  List<AttendanceDay> _attendance = const [];
  List<SalarySlip> _slips = const [];
  bool _loading = true;
  String? _error;
  late DateTime _day;
  DateTimeRange? _progressRange;
  Employee? _progressEmployee;
  AttendanceSummary? _progressSummary;

  static final _ymd = DateFormat('yyyy-MM-dd');
  static final _dayLabel = DateFormat('EEE, d MMM yyyy');
  static final _time = DateFormat('h:mm a');

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    final now = DateTime.now();
    _day = DateTime(now.year, now.month, now.day);
    _progressRange = DateTimeRange(
      start: DateTime(now.year, now.month, 1),
      end: _day,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _reloadAll());
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  Future<void> _ensureApi() async {
    final session = ref.read(sessionProvider);
    final api = ref.read(apiClientProvider);
    final host = session.hostBaseUrl;
    if (host == null || host.isEmpty) {
      throw StateError('No host configured. Open Change host and connect.');
    }
    api.setBaseUrl(host);
    final userId = session.userId;
    final role = session.role;
    if (userId == null || role == null) {
      throw StateError('Sign in again to manage staff.');
    }
    api.setAuth(userId: userId, role: role.name);
  }

  Future<void> _reloadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _ensureApi();
      final api = ref.read(apiClientProvider);
      final employees = await api.fetchEmployees();
      final attendance = await api.fetchAttendance(
        from: _ymd.format(_day),
        to: _ymd.format(_day),
      );
      final slips = await api.fetchSalarySlips();
      AttendanceSummary? summary;
      if (_progressEmployee != null && _progressRange != null) {
        summary = await api.fetchAttendanceSummary(
          employeeId: _progressEmployee!.id,
          from: _ymd.format(_progressRange!.start),
          to: _ymd.format(_progressRange!.end),
        );
      }
      if (!mounted) return;
      setState(() {
        _employees = employees;
        _attendance = attendance;
        _slips = slips;
        _progressSummary = summary;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DioException
            ? messageFromDio(e)
            : e is StateError
                ? e.message
                : e is ApiException
                    ? e.message
                    : '$e';
        _loading = false;
      });
    }
  }

  Future<void> _loadAttendanceDay() async {
    try {
      await _ensureApi();
      final rows = await ref.read(apiClientProvider).fetchAttendance(
            from: _ymd.format(_day),
            to: _ymd.format(_day),
          );
      if (!mounted) return;
      setState(() => _attendance = rows);
    } catch (_) {}
  }

  Future<void> _loadProgress() async {
    final employee = _progressEmployee;
    final range = _progressRange;
    if (employee == null || range == null) return;
    try {
      await _ensureApi();
      final summary = await ref.read(apiClientProvider).fetchAttendanceSummary(
            employeeId: employee.id,
            from: _ymd.format(range.start),
            to: _ymd.format(range.end),
          );
      final slips = await ref.read(apiClientProvider).fetchSalarySlips(employeeId: employee.id);
      if (!mounted) return;
      setState(() {
        _progressSummary = summary;
        _slips = slips;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is ApiException ? e.message : '$e')),
      );
    }
  }

  Future<void> _editEmployee([Employee? existing]) async {
    final name = TextEditingController(text: existing?.name ?? '');
    final phone = TextEditingController(text: existing?.phone ?? '');
    final email = TextEditingController(text: existing?.email ?? '');
    final title = TextEditingController(text: existing?.jobTitle ?? '');
    final notes = TextEditingController(text: existing?.notes ?? '');
    var joining = existing != null
        ? DateTime.tryParse(existing.joiningDate) ?? _today
        : _today;
    var active = existing?.active ?? true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setLocal) {
            return AlertDialog(
              title: Text(existing == null ? 'Add staff member' : 'Edit staff member'),
              content: SizedBox(
                width: 460,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(controller: name, decoration: const InputDecoration(labelText: 'Full name')),
                      const SizedBox(height: 10),
                      TextField(
                        controller: phone,
                        decoration: const InputDecoration(labelText: 'Phone'),
                        keyboardType: TextInputType.phone,
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: email,
                        decoration: const InputDecoration(labelText: 'Email (optional)'),
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: title,
                        decoration: const InputDecoration(labelText: 'Job title'),
                      ),
                      const SizedBox(height: 10),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Joining date'),
                        subtitle: Text(_ymd.format(joining)),
                        trailing: const Icon(Icons.calendar_today_outlined),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: joining,
                            firstDate: DateTime(2018),
                            lastDate: _today,
                          );
                          if (picked != null) setLocal(() => joining = picked);
                        },
                      ),
                      TextField(
                        controller: notes,
                        decoration: const InputDecoration(labelText: 'Notes'),
                        maxLines: 2,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Active'),
                        value: active,
                        onChanged: (v) => setLocal(() => active = v),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(existing == null ? 'Add' : 'Save')),
              ],
            );
          },
        );
      },
    );
    if (ok != true) return;
    if (name.text.trim().isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Name is required')));
      return;
    }
    try {
      await _ensureApi();
      final api = ref.read(apiClientProvider);
      final body = {
        'name': name.text.trim(),
        'phone': phone.text.trim().isEmpty ? null : phone.text.trim(),
        'email': email.text.trim().isEmpty ? null : email.text.trim(),
        'job_title': title.text.trim().isEmpty ? null : title.text.trim(),
        'joining_date': _ymd.format(joining),
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
        'active': active,
      };
      if (existing == null) {
        await api.createEmployee(body);
      } else {
        await api.patchEmployee(existing.id, body);
      }
      await _reloadAll();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is ApiException ? e.message : '$e')),
      );
    }
  }

  Future<void> _enrollFingerprint(Employee employee) async {
    final template = await FingerprintScanner.instance.captureForEnroll(
      context,
      employeeId: employee.id,
      employeeName: employee.name,
    );
    if (template == null) return;
    try {
      await _ensureApi();
      await ref.read(apiClientProvider).enrollFingerprint(employee.id, template);
      await _reloadAll();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Fingerprint enrolled for ${employee.name}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is ApiException ? e.message : '$e')),
      );
    }
  }

  Future<void> _clearFingerprint(Employee employee) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove fingerprint?'),
        content: Text('Clear enrolled fingerprint for ${employee.name}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _ensureApi();
      await ref.read(apiClientProvider).clearFingerprint(employee.id);
      await _reloadAll();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is ApiException ? e.message : '$e')),
      );
    }
  }

  Future<void> _punchScan() async {
    final enrolled = _employees.where((e) => e.active && e.fingerprintEnrolled).toList();
    final template = await FingerprintScanner.instance.captureForIdentify(context, enrolled: enrolled);
    if (template == null) return;
    try {
      await _ensureApi();
      final record = await ref.read(apiClientProvider).punchAttendance(template: template);
      await _loadAttendanceDay();
      if (!mounted) return;
      final action = record.isCheckedOut ? 'Checked out' : 'Checked in';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$action · ${record.employeeName}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is ApiException ? e.message : '$e')),
      );
    }
  }

  Future<void> _generateSalarySlip() async {
    final employee = _progressEmployee;
    final range = _progressRange;
    if (employee == null || range == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select a staff member first')),
      );
      return;
    }
    final rateCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Salary slip · ${employee.name}'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Period: ${_ymd.format(range.start)} → ${_ymd.format(range.end)}'),
              if (_progressSummary != null) ...[
                const SizedBox(height: 6),
                Text('Hours: ${_progressSummary!.hoursLabel} · ${_progressSummary!.daysWorked} day(s)'),
              ],
              const SizedBox(height: 14),
              TextField(
                controller: rateCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Hourly rate (Rs)',
                  hintText: 'e.g. 250',
                ),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Generate')),
        ],
      ),
    );
    if (ok != true) return;
    final rateRs = double.tryParse(rateCtrl.text.trim());
    if (rateRs == null || rateRs < 0) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid hourly rate')));
      return;
    }
    final hourlyRateCents = (rateRs * 100).round();
    try {
      await _ensureApi();
      final slip = await ref.read(apiClientProvider).generateSalarySlip(
            employeeId: employee.id,
            fromDate: _ymd.format(range.start),
            toDate: _ymd.format(range.end),
            hourlyRateCents: hourlyRateCents,
          );
      await _loadProgress();
      if (!mounted) return;
      await _showSalarySlip(slip);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is ApiException ? e.message : '$e')),
      );
    }
  }

  Future<void> _showSalarySlip(SalarySlip slip) async {
    final currency = ref.read(currencyProvider);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Salary slip'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(slip.employeeName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              if (slip.employeeJobTitle?.isNotEmpty == true) Text(slip.employeeJobTitle!),
              if (slip.employeePhone?.isNotEmpty == true) Text(slip.employeePhone!),
              const Divider(height: 24),
              _kv('Period', '${slip.fromDate} → ${slip.toDate}'),
              _kv('Days worked', '${slip.daysWorked}'),
              _kv('Hours', slip.hoursLabel),
              _kv('Rate', '${Money.format(slip.hourlyRateCents, currency)} / hr'),
              const SizedBox(height: 8),
              _kv('Gross pay', Money.format(slip.grossCents, currency), emphasis: true),
              const SizedBox(height: 8),
              Text(
                'Generated ${_dayLabel.format(DateTime.tryParse(slip.generatedAt)?.toLocal() ?? DateTime.now())}',
                style: const TextStyle(color: TillColors.muted, fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }

  Widget _kv(String k, String v, {bool emphasis = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(child: Text(k, style: TextStyle(color: TillColors.muted, fontWeight: emphasis ? FontWeight.w700 : FontWeight.w500))),
          Text(v, style: TextStyle(fontWeight: emphasis ? FontWeight.w800 : FontWeight.w600, fontSize: emphasis ? 18 : 14)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Staff Management', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w700, letterSpacing: -0.72)),
          const SizedBox(height: 12),
          TabBar(
            controller: _tabs,
            labelColor: TillColors.primary,
            unselectedLabelColor: TillColors.muted,
            indicatorColor: TillColors.primary,
            tabs: const [
              Tab(text: 'Staff'),
              Tab(text: 'Attendance'),
              Tab(text: 'Progress & payroll'),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, style: const TextStyle(color: TillColors.muted)),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _reloadAll, child: const Text('Retry')),
                  ],
                ),
              ),
            )
          else
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  _staffTab(),
                  _attendanceTab(),
                  _progressTab(),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _staffTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('Directory', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            FilledButton.icon(
              onPressed: () => _editEmployee(),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Add staff'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: _employees.isEmpty
                ? const Center(child: Text('No staff yet. Add your first team member.', style: TextStyle(color: TillColors.muted)))
                : ListView.separated(
                    itemCount: _employees.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final e = _employees[i];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: TillColors.primary.withValues(alpha: 0.12),
                          child: Text(
                            e.name.isNotEmpty ? e.name.characters.first.toUpperCase() : '?',
                            style: const TextStyle(color: TillColors.primary, fontWeight: FontWeight.w800),
                          ),
                        ),
                        title: Text(e.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          [
                            if (e.jobTitle?.isNotEmpty == true) e.jobTitle!,
                            if (e.phone?.isNotEmpty == true) e.phone!,
                            'Joined ${e.joiningDate}',
                          ].join(' · '),
                        ),
                        trailing: Wrap(
                          spacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Chip(
                              label: Text(e.fingerprintEnrolled ? 'Fingerprint' : 'No fingerprint'),
                              avatar: Icon(
                                e.fingerprintEnrolled ? Icons.fingerprint : Icons.fingerprint_outlined,
                                size: 16,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            if (!e.active)
                              const Chip(
                                label: Text('Inactive'),
                                visualDensity: VisualDensity.compact,
                              ),
                            IconButton(
                              tooltip: e.fingerprintEnrolled ? 'Re-enroll fingerprint' : 'Enroll fingerprint',
                              onPressed: () => _enrollFingerprint(e),
                              icon: const Icon(Icons.fingerprint),
                            ),
                            if (e.fingerprintEnrolled)
                              IconButton(
                                tooltip: 'Remove fingerprint',
                                onPressed: () => _clearFingerprint(e),
                                icon: const Icon(Icons.link_off),
                              ),
                            IconButton(
                              tooltip: 'Edit',
                              onPressed: () => _editEmployee(e),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _attendanceTab() {
    final byEmployee = {for (final a in _attendance) a.employeeId: a};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () {
                setState(() => _day = _day.subtract(const Duration(days: 1)));
                _loadAttendanceDay();
              },
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                _day == _today ? 'Today · ${_dayLabel.format(_day)}' : _dayLabel.format(_day),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                textAlign: TextAlign.center,
              ),
            ),
            IconButton(
              onPressed: _day.isBefore(_today)
                  ? () {
                      setState(() => _day = _day.add(const Duration(days: 1)));
                      _loadAttendanceDay();
                    }
                  : null,
              icon: const Icon(Icons.chevron_right),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: _punchScan,
              icon: const Icon(Icons.fingerprint),
              label: const Text('Scan in / out'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'Morning scan = check-in · Evening scan = check-out. Hours are counted only after both.',
          style: TextStyle(color: TillColors.muted, fontSize: 13),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: ListView(
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(flex: 3, child: Text('Staff', style: TextStyle(color: TillColors.muted, fontWeight: FontWeight.w600))),
                      Expanded(child: Text('In', style: TextStyle(color: TillColors.muted, fontWeight: FontWeight.w600))),
                      Expanded(child: Text('Out', style: TextStyle(color: TillColors.muted, fontWeight: FontWeight.w600))),
                      Expanded(child: Text('Hours', style: TextStyle(color: TillColors.muted, fontWeight: FontWeight.w600))),
                      Expanded(child: Text('Status', style: TextStyle(color: TillColors.muted, fontWeight: FontWeight.w600))),
                    ],
                  ),
                ),
                const Divider(height: 1),
                for (final e in _employees.where((x) => x.active))
                  _attendanceRow(e, byEmployee[e.id]),
                if (_employees.where((x) => x.active).isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('No active staff', style: TextStyle(color: TillColors.muted))),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _attendanceRow(Employee employee, AttendanceDay? day) {
    String fmt(String? iso) {
      if (iso == null || iso.isEmpty) return '—';
      final dt = DateTime.tryParse(iso)?.toLocal();
      return dt == null ? '—' : _time.format(dt);
    }

    final status = day == null
        ? 'Absent'
        : day.isComplete
            ? 'Complete'
            : day.isCheckedIn
                ? 'On duty'
                : 'Absent';
    final color = status == 'Complete'
        ? TillColors.success
        : status == 'On duty'
            ? TillColors.amber
            : TillColors.muted;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(employee.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                if (employee.jobTitle?.isNotEmpty == true)
                  Text(employee.jobTitle!, style: const TextStyle(color: TillColors.muted, fontSize: 12)),
              ],
            ),
          ),
          Expanded(child: Text(fmt(day?.checkInAt))),
          Expanded(child: Text(fmt(day?.checkOutAt))),
          Expanded(child: Text(day == null || day.workedMinutes == 0 ? '—' : day.hoursLabel)),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(status, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _progressTab() {
    final currency = ref.watch(currencyProvider);
    final range = _progressRange;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 280,
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: ListView(
              children: [
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Select staff', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                const Divider(height: 1),
                for (final e in _employees)
                  ListTile(
                    selected: _progressEmployee?.id == e.id,
                    title: Text(e.name),
                    subtitle: Text(e.jobTitle ?? e.phone ?? ''),
                    onTap: () {
                      setState(() => _progressEmployee = e);
                      _loadProgress();
                    },
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _progressEmployee?.name ?? 'Choose a staff member',
                              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              range == null
                                  ? ''
                                  : '${_ymd.format(range.start)} → ${_ymd.format(range.end)}',
                              style: const TextStyle(color: TillColors.muted),
                            ),
                          ],
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final picked = await showDateRangePicker(
                            context: context,
                            firstDate: DateTime(2018),
                            lastDate: _today,
                            initialDateRange: range,
                          );
                          if (picked == null) return;
                          setState(() {
                            _progressRange = DateTimeRange(
                              start: DateTime(picked.start.year, picked.start.month, picked.start.day),
                              end: DateTime(picked.end.year, picked.end.month, picked.end.day),
                            );
                          });
                          await _loadProgress();
                        },
                        icon: const Icon(Icons.date_range),
                        label: const Text('Range'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: _progressEmployee == null ? null : _generateSalarySlip,
                        icon: const Icon(Icons.receipt_long),
                        label: const Text('Generate salary slip'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _stat(
                      'Hours',
                      _progressSummary?.hoursLabel ?? '—',
                      Icons.schedule,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _stat(
                      'Days worked',
                      _progressSummary == null ? '—' : '${_progressSummary!.daysWorked}',
                      Icons.event_available,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _stat(
                      'Slips',
                      '${_slips.where((s) => s.employeeId == _progressEmployee?.id).length}',
                      Icons.description_outlined,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: _progressEmployee == null
                      ? const Center(child: Text('Select staff to view progress', style: TextStyle(color: TillColors.muted)))
                      : DefaultTabController(
                          length: 2,
                          child: Column(
                            children: [
                              const TabBar(
                                labelColor: TillColors.primary,
                                tabs: [
                                  Tab(text: 'Attendance log'),
                                  Tab(text: 'Salary slips'),
                                ],
                              ),
                              Expanded(
                                child: TabBarView(
                                  children: [
                                    _progressDaysList(),
                                    _progressSlipsList(currency),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _progressDaysList() {
    final days = _progressSummary?.days ?? const <AttendanceDay>[];
    if (days.isEmpty) {
      return const Center(child: Text('No attendance in this range', style: TextStyle(color: TillColors.muted)));
    }
    return ListView.separated(
      itemCount: days.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final d = days[i];
        return ListTile(
          title: Text(d.dayKey, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
            [
              if (d.checkInAt != null) 'In ${_time.format(DateTime.parse(d.checkInAt!).toLocal())}',
              if (d.checkOutAt != null) 'Out ${_time.format(DateTime.parse(d.checkOutAt!).toLocal())}',
            ].join(' · '),
          ),
          trailing: Text(d.workedMinutes > 0 ? d.hoursLabel : 'Open', style: const TextStyle(fontWeight: FontWeight.w700)),
        );
      },
    );
  }

  Widget _progressSlipsList(String currency) {
    final slips = _slips.where((s) => s.employeeId == _progressEmployee?.id).toList();
    if (slips.isEmpty) {
      return const Center(child: Text('No salary slips yet', style: TextStyle(color: TillColors.muted)));
    }
    return ListView.separated(
      itemCount: slips.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final s = slips[i];
        return ListTile(
          title: Text('${s.fromDate} → ${s.toDate}', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${s.hoursLabel} · ${s.daysWorked} days · ${Money.format(s.hourlyRateCents, currency)}/hr'),
          trailing: Text(Money.format(s.grossCents, currency), style: const TextStyle(fontWeight: FontWeight.w800)),
          onTap: () => _showSalarySlip(s),
        );
      },
    );
  }

  Widget _stat(String label, String value, IconData icon) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(icon, color: TillColors.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(color: TillColors.muted, fontSize: 12, fontWeight: FontWeight.w600)),
                  Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
