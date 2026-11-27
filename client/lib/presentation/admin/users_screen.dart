import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/models.dart';
import '../../domain/validation_limits.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';

class UsersScreen extends ConsumerStatefulWidget {
  const UsersScreen({super.key});

  @override
  ConsumerState<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends ConsumerState<UsersScreen> {
  List<StaffUser> _users = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final users = await ref.read(apiClientProvider).fetchUsers();
      await ref.read(localDbProvider).replaceUsers(users);
      if (!mounted) return;
      setState(() {
        _users = users;
        _loading = false;
      });
    } catch (_) {
      final local = await ref.read(localDbProvider).listUsers();
      if (!mounted) return;
      setState(() {
        _users = local;
        _loading = false;
      });
    }
  }

  bool _validPin(String pin) =>
      pin.length >= ValidationLimits.pinMin &&
      pin.length <= ValidationLimits.pinMax &&
      RegExp(r'^\d+$').hasMatch(pin);

  Future<void> _createWaiter() async {
    final name = TextEditingController();
    final pin = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create Waiter'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              maxLength: ValidationLimits.userName,
              decoration: const InputDecoration(labelText: 'Name', counterText: ''),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: pin,
              maxLength: ValidationLimits.pinMax,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'PIN',
                helperText: '${ValidationLimits.pinMin}–${ValidationLimits.pinMax} digits',
                counterText: '',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Create')),
        ],
      ),
    );
    if (ok != true) return;
    final n = name.text.trim();
    final p = pin.text.trim();
    name.dispose();
    pin.dispose();
    if (n.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Name is required')));
      return;
    }
    if (!_validPin(p)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'PIN must be ${ValidationLimits.pinMin}–${ValidationLimits.pinMax} digits',
          ),
        ),
      );
      return;
    }
    try {
      await ref.read(apiClientProvider).createWaiter(name: n, pin: p);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not create waiter: $e')));
    }
  }

  Future<void> _resetPin(StaffUser user) async {
    final pin = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Reset PIN for ${user.name}'),
        content: TextField(
          controller: pin,
          maxLength: ValidationLimits.pinMax,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            labelText: 'New PIN',
            helperText: '${ValidationLimits.pinMin}–${ValidationLimits.pinMax} digits',
            counterText: '',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Reset')),
        ],
      ),
    );
    if (ok != true) return;
    final p = pin.text.trim();
    pin.dispose();
    if (!_validPin(p)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'PIN must be ${ValidationLimits.pinMin}–${ValidationLimits.pinMax} digits',
          ),
        ),
      );
      return;
    }
    try {
      await ref.read(apiClientProvider).patchUser(user.id, {'pin': p});
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not reset PIN: $e')));
    }
  }

  Future<void> _toggle(StaffUser user, bool active) async {
    try {
      await ref.read(apiClientProvider).patchUser(user.id, {'active': active});
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not update user: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Staff Management', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w700, letterSpacing: -0.72)),
                    SizedBox(height: 8),
                    Text('Manage terminal access and PINs for restaurant staff.', style: TextStyle(color: TillColors.muted, fontSize: 16)),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _createWaiter,
                icon: const Icon(Icons.add, size: 14),
                label: const Text('Create Waiter'),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Expanded(
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      children: [
                        Container(
                          color: TillColors.headerFill,
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                          child: const Row(
                            children: [
                              Expanded(flex: 3, child: Text('Staff Name', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, letterSpacing: 0.6, color: TillColors.muted))),
                              Expanded(flex: 2, child: Text('Role', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, letterSpacing: 0.6, color: TillColors.muted))),
                              Expanded(child: Text('Status', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, letterSpacing: 0.6, color: TillColors.muted))),
                              SizedBox(width: 140, child: Text('Actions', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, letterSpacing: 0.6, color: TillColors.muted))),
                            ],
                          ),
                        ),
                        for (var i = 0; i < _users.length; i++) _row(_users[i], i.isOdd),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(StaffUser user, bool striped) {
    return Container(
      color: striped ? const Color(0x80F7F9FB) : Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Opacity(
        opacity: user.active ? 1 : 0.5,
        child: Row(
          children: [
            Expanded(flex: 3, child: Text(user.name, style: const TextStyle(fontWeight: FontWeight.w500))),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: const Color(0xFFECEEF0), borderRadius: BorderRadius.circular(2)),
                  child: Text(user.role == UserRole.admin ? 'Admin' : 'Waiter', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: TillColors.muted)),
                ),
              ),
            ),
            Expanded(
              child: Switch(
                value: user.active,
                activeTrackColor: TillColors.primary,
                onChanged: (v) => _toggle(user, v),
              ),
            ),
            SizedBox(
              width: 140,
              child: Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  onPressed: user.active ? () => _resetPin(user) : null,
                  icon: const Icon(Icons.refresh, size: 15),
                  label: const Text('Reset PIN'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
