import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/api/api_client.dart';
import '../../data/biometrics/fingerprint_scanner.dart';
import '../../domain/models/models.dart';
import '../../domain/validation_limits.dart';
import '../../providers.dart';
import '../../ui/theme/app_colors.dart';
import '../../ui/widgets/page_header.dart';

class StaffManagementScreen extends ConsumerStatefulWidget {
  const StaffManagementScreen({super.key, this.query = ''});

  final String query;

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
  String? _lastPunchLabel;

  static final _ymd = DateFormat('yyyy-MM-dd');
  static final _dayLabel = DateFormat('EEE d MMM');
  static final _dayLabelLong = DateFormat('EEE, d MMM yyyy');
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
                      TextField(
                        controller: name,
                        maxLength: ValidationLimits.staffName,
                        decoration: const InputDecoration(
                          labelText: 'Full name',
                          counterText: '',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: phone,
                        maxLength: ValidationLimits.staffPhone,
                        decoration: const InputDecoration(
                          labelText: 'Phone',
                          counterText: '',
                        ),
                        keyboardType: TextInputType.phone,
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: email,
                        maxLength: ValidationLimits.staffEmail,
                        decoration: const InputDecoration(
                          labelText: 'Email (optional)',
                          counterText: '',
                        ),
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: title,
                        maxLength: ValidationLimits.staffJobTitle,
                        decoration: const InputDecoration(
                          labelText: 'Job title',
                          counterText: '',
                        ),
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
                        maxLength: ValidationLimits.staffNotes,
                        decoration: const InputDecoration(
                          labelText: 'Notes',
                          counterText: '',
                        ),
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
      final action = record.isCheckedOut ? 'out' : 'in';
      final when = DateTime.tryParse(record.checkOutAt ?? record.checkInAt ?? '')?.toLocal();
      setState(() {
        _lastPunchLabel =
            '${record.employeeName} · $action at ${when == null ? 'now' : _time.format(when)}';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${record.isCheckedOut ? 'Checked out' : 'Checked in'} · ${record.employeeName}')),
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
                'Generated ${_dayLabelLong.format(DateTime.tryParse(slip.generatedAt)?.toLocal() ?? DateTime.now())}',
                style: const TextStyle(color: AppColors.textSubtle, fontSize: 12),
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
          Expanded(child: Text(k, style: TextStyle(color: AppColors.textSubtle, fontWeight: emphasis ? FontWeight.w700 : FontWeight.w500))),
          Text(v, style: TextStyle(fontWeight: emphasis ? FontWeight.w800 : FontWeight.w600, fontSize: emphasis ? 18 : 14)),
        ],
      ),
    );
  }

  List<Employee> get _filteredEmployees {
    final q = widget.query.trim().toLowerCase();
    if (q.isEmpty) return _employees;
    return _employees
        .where(
          (e) =>
              e.name.toLowerCase().contains(q) ||
              (e.jobTitle ?? '').toLowerCase().contains(q) ||
              (e.phone ?? '').toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final empCount = _filteredEmployees.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Staff',
          subtitle: 'Employees, fingerprint attendance and salary slips.',
          actions: [
            FilledButton(
              onPressed: () => _editEmployee(),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.surface,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text(
                '+ Add employee',
                style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: AnimatedBuilder(
            animation: _tabs,
            builder: (context, _) {
              return DecoratedBox(
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: AppColors.border)),
                ),
                child: Row(
                  children: [
                    _StaffTabBtn(
                      label: 'Employees · $empCount',
                      selected: _tabs.index == 0,
                      onTap: () => _tabs.animateTo(0),
                    ),
                    _StaffTabBtn(
                      label: 'Attendance',
                      selected: _tabs.index == 1,
                      onTap: () => _tabs.animateTo(1),
                    ),
                    _StaffTabBtn(
                      label: 'Progress and payroll',
                      selected: _tabs.index == 2,
                      onTap: () => _tabs.animateTo(2),
                    ),
                  ],
                ),
              );
            },
          ),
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
                  Text(_error!, style: const TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle)),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _reloadAll, child: const Text('Retry')),
                ],
              ),
            ),
          )
        else
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: TabBarView(
                controller: _tabs,
                children: [
                  _staffTab(),
                  _attendanceTab(),
                  _progressTab(),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _staffTab() {
    final employees = _filteredEmployees;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: employees.isEmpty
            ? const Center(
                child: Text(
                  'No staff yet. Add your first team member.',
                  style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                ),
              )
            : ListView.separated(
                itemCount: employees.length,
                separatorBuilder: (_, __) => const Divider(height: 1, color: AppColors.border),
                itemBuilder: (context, i) {
                  final e = employees[i];
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    leading: CircleAvatar(
                      backgroundColor: AppColors.primaryTint,
                      child: Text(
                        e.name.isNotEmpty ? e.name.characters.first.toUpperCase() : '?',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    title: Text(
                      e.name,
                      style: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      [
                        if (e.jobTitle?.isNotEmpty == true) e.jobTitle!,
                        if (e.phone?.isNotEmpty == true) e.phone!,
                        'Joined ${e.joiningDate}',
                      ].join(' · '),
                      style: const TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle, fontSize: 13),
                    ),
                    trailing: Wrap(
                      spacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: e.fingerprintEnrolled ? AppColors.successBg : AppColors.neutralBadgeBg,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            e.fingerprintEnrolled ? 'Fingerprint' : 'No fingerprint',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: e.fingerprintEnrolled ? AppColors.successText : AppColors.neutralBadgeText,
                            ),
                          ),
                        ),
                        if (!e.active)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.dangerBg,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'Inactive',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.dangerText,
                              ),
                            ),
                          ),
                        IconButton(
                          tooltip: e.fingerprintEnrolled ? 'Re-enroll fingerprint' : 'Enroll fingerprint',
                          onPressed: () => _enrollFingerprint(e),
                          icon: const Icon(Icons.fingerprint, color: AppColors.textMuted),
                        ),
                        if (e.fingerprintEnrolled)
                          IconButton(
                            tooltip: 'Remove fingerprint',
                            onPressed: () => _clearFingerprint(e),
                            icon: const Icon(Icons.link_off, color: AppColors.textMuted),
                          ),
                        IconButton(
                          tooltip: 'Edit',
                          onPressed: () => _editEmployee(e),
                          icon: const Icon(Icons.edit_outlined, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _attendanceTab() {
    final byEmployee = {for (final a in _attendance) a.employeeId: a};
    final active = _filteredEmployees.where((x) => x.active).toList();
    final present = active.where((e) {
      final d = byEmployee[e.id];
      return d != null && d.isCheckedIn;
    }).length;
    final notIn = active.length - present;

    return LayoutBuilder(
      builder: (context, constraints) {
        final punch = _PunchCard(
          lastPunchLabel: _lastPunchLabel,
          onScan: _punchScan,
        );
        final roster = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _day,
                      firstDate: DateTime(2018),
                      lastDate: _today,
                    );
                    if (picked == null) return;
                    setState(() => _day = DateTime(picked.year, picked.month, picked.day));
                    await _loadAttendanceDay();
                  },
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    side: const BorderSide(color: AppColors.borderStrong),
                    foregroundColor: AppColors.text,
                    backgroundColor: AppColors.surface,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text(
                    _day == _today ? 'Today · ${_dayLabel.format(_day)}' : _dayLabel.format(_day),
                    style: const TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  onPressed: () {
                    setState(() => _day = _day.subtract(const Duration(days: 1)));
                    _loadAttendanceDay();
                  },
                  icon: const Icon(Icons.chevron_left),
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
                _CountBadge(label: '$present present', bg: AppColors.successBg, fg: AppColors.successText),
                _CountBadge(label: '$notIn not in yet', bg: AppColors.dangerBg, fg: AppColors.dangerText),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: active.isEmpty
                      ? const Center(
                          child: Text(
                            'No active staff',
                            style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                          ),
                        )
                      : LayoutBuilder(
                          builder: (context, c) {
                            return SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: SizedBox(
                                width: c.maxWidth < 600 ? 600 : c.maxWidth,
                                child: Column(
                                  children: [
                                    Container(
                                      color: AppColors.background,
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                      child: const Row(
                                        children: [
                                          Expanded(flex: 3, child: Text('Employee', style: _th)),
                                          Expanded(flex: 2, child: Text('Job', style: _th)),
                                          Expanded(child: Text('In', style: _th)),
                                          Expanded(child: Text('Out', style: _th)),
                                          Expanded(child: Text('Hours', style: _th)),
                                          Expanded(child: Text('Status', style: _th)),
                                        ],
                                      ),
                                    ),
                                    Expanded(
                                      child: ListView.builder(
                                        itemCount: active.length,
                                        itemBuilder: (context, i) {
                                          final e = active[i];
                                          return _attendanceRow(e, byEmployee[e.id]);
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ),
            ),
          ],
        );

        if (constraints.maxWidth < 860) {
          return Column(
            children: [
              punch,
              const SizedBox(height: 16),
              Expanded(child: roster),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 320, child: punch),
            const SizedBox(width: 16),
            Expanded(child: roster),
          ],
        );
      },
    );
  }

  Widget _attendanceRow(Employee employee, AttendanceDay? day) {
    String fmt(String? iso, {String empty = 'Not yet'}) {
      if (iso == null || iso.isEmpty) return empty;
      final dt = DateTime.tryParse(iso)?.toLocal();
      return dt == null ? empty : _time.format(dt);
    }

    final present = day != null && day.isCheckedIn;
    final onShift = present && !day.isCheckedOut;
    final statusLabel = !present
        ? 'Not in'
        : day.isComplete
            ? 'Complete'
            : 'Present';
    final statusBg = !present ? AppColors.dangerBg : AppColors.successBg;
    final statusFg = !present ? AppColors.dangerText : AppColors.successText;

    final String hours;
    if (day == null) {
      hours = '0h';
    } else if (onShift) {
      hours = _liveHours(day.checkInAt!);
    } else if (day.workedMinutes == 0) {
      hours = '0h';
    } else {
      hours = day.hoursLabel;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              employee.name,
              style: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 14),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              employee.jobTitle?.isNotEmpty == true ? employee.jobTitle! : '—',
              style: const TextStyle(fontFamily: 'Inter', fontSize: 14),
            ),
          ),
          Expanded(
            child: Text(
              fmt(day?.checkInAt),
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                color: present ? AppColors.text : AppColors.textSubtle,
              ),
            ),
          ),
          Expanded(
            child: Text(
              onShift ? 'On shift' : fmt(day?.checkOutAt),
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                color: onShift || !present ? AppColors.textSubtle : AppColors.text,
              ),
            ),
          ),
          Expanded(
            child: Text(
              hours,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: statusBg, borderRadius: BorderRadius.circular(6)),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: statusFg,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _liveHours(String checkInIso) {
    final start = DateTime.tryParse(checkInIso)?.toLocal();
    if (start == null) return '0h';
    final mins = DateTime.now().difference(start).inMinutes.clamp(0, 24 * 60);
    final h = mins ~/ 60;
    final m = mins % 60;
    return '${h}h ${m}m';
  }

  Widget _progressTab() {
    final currency = ref.watch(currencyProvider);
    final range = _progressRange;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 280,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ListView(
                children: [
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Select staff',
                      style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700),
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.border),
                  for (final e in _filteredEmployees)
                    ListTile(
                      selected: _progressEmployee?.id == e.id,
                      selectedTileColor: AppColors.primaryTint,
                      title: Text(e.name, style: const TextStyle(fontFamily: 'Inter')),
                      subtitle: Text(
                        e.jobTitle ?? e.phone ?? '',
                        style: const TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                      ),
                      onTap: () {
                        setState(() => _progressEmployee = e);
                        _loadProgress();
                      },
                    ),
                ],
              ),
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
                              style: const TextStyle(color: AppColors.textSubtle),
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
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: _progressEmployee == null
                        ? const Center(
                            child: Text(
                              'Select staff to view progress',
                              style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                            ),
                          )
                        : DefaultTabController(
                            length: 2,
                            child: Column(
                              children: [
                                const TabBar(
                                  labelColor: AppColors.primary,
                                  unselectedLabelColor: AppColors.textMuted,
                                  indicatorColor: AppColors.primary,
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
      return const Center(child: Text('No attendance in this range', style: TextStyle(color: AppColors.textSubtle)));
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
      return const Center(child: Text('No salary slips yet', style: TextStyle(color: AppColors.textSubtle)));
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
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    color: AppColors.textSubtle,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 20, fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _th = TextStyle(
  fontFamily: 'Inter',
  fontSize: 12,
  fontWeight: FontWeight.w600,
  color: AppColors.textSubtle,
);

class _StaffTabBtn extends StatelessWidget {
  const _StaffTabBtn({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? AppColors.primary : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? AppColors.text : AppColors.textMuted,
          ),
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.label, required this.bg, required this.fg});

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(
        label,
        style: TextStyle(fontFamily: 'Inter', fontSize: 12, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

class _PunchCard extends StatelessWidget {
  const _PunchCard({required this.lastPunchLabel, required this.onScan});

  final String? lastPunchLabel;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onScan,
              customBorder: const CircleBorder(),
              child: Container(
                width: 112,
                height: 112,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.ink,
                  border: Border.all(color: AppColors.textMuted.withValues(alpha: 0.45), width: 2),
                ),
                child: const Icon(Icons.fingerprint, size: 56, color: AppColors.primary),
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Place finger to punch',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.surface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Tap to scan. The first scan of the day punches in, the next one punches out.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              color: AppColors.surface.withValues(alpha: 0.72),
            ),
          ),
          const Spacer(),
          Divider(color: AppColors.surface.withValues(alpha: 0.12)),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Last punch',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    color: AppColors.surface.withValues(alpha: 0.72),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  lastPunchLabel ?? 'No punch yet today',
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.surface,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
