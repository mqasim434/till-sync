import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

class UsersScreen extends ConsumerStatefulWidget {
  const UsersScreen({super.key, this.query = ''});

  final String query;

  @override
  ConsumerState<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends ConsumerState<UsersScreen> {
  List<StaffUser> _users = [];
  bool _loading = true;
  bool _creating = false;
  UserRole _createRole = UserRole.waiter;
  final _name = TextEditingController();
  final _pin = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    super.dispose();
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

  bool _validPin(String pin) => isValidPin(pin);

  Future<void> _createWaiter() async {
    final n = _name.text.trim();
    final p = _pin.text.trim();
    if (n.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Name is required')));
      return;
    }
    if (!_validPin(p)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'PIN must be ${ValidationLimits.pinMin}–${ValidationLimits.pinMax} digits',
          ),
        ),
      );
      return;
    }
    final clash = _users.where(
      (u) => u.active && u.name.toLowerCase() == n.toLowerCase(),
    );
    if (clash.isNotEmpty) {
      final existing = clash.first;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'A ${existing.role.name} named “${existing.name}” already exists — pick a different name',
          ),
        ),
      );
      return;
    }
    setState(() => _creating = true);
    try {
      await ref.read(apiClientProvider).createUser(name: n, pin: p, role: _createRole);
      _name.clear();
      _pin.clear();
      await _load();
      if (!mounted) return;
      final label = _createRole == UserRole.kitchen ? 'Kitchen' : 'Waiter';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$label “$n” created')));
    } catch (e) {
      if (!mounted) return;
      final msg = e is ApiException ? e.message : e.toString();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _creating = false);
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

  static const _appChoices = <(String id, String label)>[
    ('core', 'Core POS (booth, menu, orders, users)'),
    ('tables', 'Tables'),
    ('inventory', 'Stock'),
    ('staff', 'Staff'),
    ('expenses', 'Expenses'),
    ('reports', 'Sales & analytics'),
  ];

  Future<void> _editApps(StaffUser user) async {
    final licensed = ref.read(licenseProvider).modules.toSet();
    final initial = user.allowedModules == null
        ? <String>{...licensed, 'core'}
        : user.allowedModules!.toSet();
    final selected = {...initial};
    var useDefault = user.allowedModules == null;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            return AlertDialog(
              title: Text('Apps for ${user.name}'),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CheckboxListTile(
                      value: useDefault,
                      title: const Text('All licensed modules (role default)'),
                      controlAffinity: ListTileControlAffinity.leading,
                      onChanged: (v) => setLocal(() {
                        useDefault = v ?? true;
                        if (useDefault) {
                          selected
                            ..clear()
                            ..addAll(licensed)
                            ..add('core');
                        }
                      }),
                    ),
                    const Divider(),
                    for (final (id, label) in _appChoices)
                      CheckboxListTile(
                        value: selected.contains(id),
                        title: Text(label),
                        subtitle: licensed.contains(id) || id == 'core'
                            ? null
                            : const Text('Not in this license'),
                        controlAffinity: ListTileControlAffinity.leading,
                        onChanged: useDefault
                            ? null
                            : (v) => setLocal(() {
                                  if (v == true) {
                                    selected.add(id);
                                  } else {
                                    selected.remove(id);
                                  }
                                }),
                      ),
                    if (user.role == UserRole.admin)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'Admins always see Settings.',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
              ],
            );
          },
        );
      },
    );
    if (ok != true) return;
    try {
      await ref.read(apiClientProvider).patchUser(user.id, {
        'allowed_modules': useDefault ? null : selected.toList(),
      });
      await _load();
      final session = ref.read(sessionProvider);
      if (session.userId == user.id) {
        await ref.read(sessionProvider.notifier).login(
              userId: user.id,
              name: user.name,
              role: user.role,
              allowedModules: useDefault ? null : selected.toList(),
            );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save apps: $e')),
      );
    }
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
  }

  (Color, Color) _avatarColors(StaffUser user) {
    if (user.role == UserRole.admin) return (AppColors.text, AppColors.surface);
    if (!user.active) return (AppColors.neutralBadgeBg, AppColors.textMuted);
    final palette = [
      (AppColors.primaryTint, AppColors.primaryHover),
      (AppColors.successBg, AppColors.successText),
      (AppColors.infoBg, AppColors.info),
      (AppColors.warningBg, AppColors.warningText),
    ];
    return palette[user.name.hashCode.abs() % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.query.trim().toLowerCase();
    final rows = q.isEmpty
        ? _users
        : _users.where((u) => u.name.toLowerCase().contains(q) || u.role.name.contains(q)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(
          title: 'Users',
          subtitle: 'Who can sign in to the counter and waiter tablets. Employees, attendance and payroll live in Staff.',
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 900;
                final table = _UsersTable(
                  loading: _loading,
                  users: rows,
                  initials: _initials,
                  avatarColors: _avatarColors,
                  onToggle: _toggle,
                  onResetPin: _resetPin,
                  onEditApps: _editApps,
                );
                final create = _CreateWaiterPanel(
                  name: _name,
                  pin: _pin,
                  creating: _creating,
                  role: _createRole,
                  onRole: (r) => setState(() => _createRole = r),
                  onCreate: _createWaiter,
                );
                if (!wide) {
                  return ListView(
                    children: [
                      SizedBox(height: 420, child: table),
                      const SizedBox(height: 16),
                      create,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: table),
                    const SizedBox(width: 16),
                    SizedBox(width: 340, child: create),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _UsersTable extends StatelessWidget {
  const _UsersTable({
    required this.loading,
    required this.users,
    required this.initials,
    required this.avatarColors,
    required this.onToggle,
    required this.onResetPin,
    required this.onEditApps,
  });

  final bool loading;
  final List<StaffUser> users;
  final String Function(String) initials;
  final (Color, Color) Function(StaffUser) avatarColors;
  final Future<void> Function(StaffUser, bool) onToggle;
  final ValueChanged<StaffUser> onResetPin;
  final ValueChanged<StaffUser> onEditApps;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : users.isEmpty
                ? const Center(
                    child: Text(
                      'No users yet',
                      style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      return SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: constraints.maxWidth < 640 ? 640 : constraints.maxWidth,
                          child: Column(
                            children: [
                              Container(
                                color: AppColors.background,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                child: const Row(
                                  children: [
                                    Expanded(flex: 3, child: _H('Name')),
                                    Expanded(flex: 2, child: _H('Role')),
                                    Expanded(child: _H('PIN')),
                                    Expanded(flex: 2, child: _H('Last sign-in')),
                                    Expanded(child: _H('Active')),
                                    SizedBox(
                                      width: 168,
                                      child: Align(
                                        alignment: Alignment.centerRight,
                                        child: _H('Actions'),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: ListView.builder(
                                  itemCount: users.length,
                                  itemBuilder: (context, i) {
                                    final user = users[i];
                                    final (bg, fg) = avatarColors(user);
                                    final isAdmin = user.role == UserRole.admin;
                                    return Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                      decoration: const BoxDecoration(
                                        border: Border(bottom: BorderSide(color: AppColors.border)),
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            flex: 3,
                                            child: Row(
                                              children: [
                                                Container(
                                                  width: 36,
                                                  height: 36,
                                                  alignment: Alignment.center,
                                                  decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
                                                  child: Text(
                                                    initials(user.name),
                                                    style: TextStyle(
                                                      fontFamily: 'Inter',
                                                      fontSize: 13,
                                                      fontWeight: FontWeight.w700,
                                                      color: fg,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Flexible(
                                                  child: Text(
                                                    user.name,
                                                    style: TextStyle(
                                                      fontFamily: 'Inter',
                                                      fontSize: 14,
                                                      fontWeight: FontWeight.w700,
                                                      color: user.active ? AppColors.text : AppColors.textMuted,
                                                    ),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Expanded(
                                            flex: 2,
                                            child: Align(
                                              alignment: Alignment.centerLeft,
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: isAdmin ? AppColors.text : AppColors.neutralBadgeBg,
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  isAdmin ? 'Admin · desktop only' : 'Waiter',
                                                  style: TextStyle(
                                                    fontFamily: 'Inter',
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color: isAdmin ? AppColors.surface : AppColors.textMuted,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          const Expanded(
                                            child: Text(
                                              '••••',
                                              style: TextStyle(
                                                fontFamily: 'Inter',
                                                fontSize: 14,
                                                letterSpacing: 3,
                                              ),
                                            ),
                                          ),
                                          const Expanded(
                                            flex: 2,
                                            child: Text(
                                              '—',
                                              style: TextStyle(
                                                fontFamily: 'Inter',
                                                fontSize: 13,
                                                color: AppColors.textMuted,
                                              ),
                                            ),
                                          ),
                                          Expanded(
                                            child: Align(
                                              alignment: Alignment.centerLeft,
                                              child: Switch(
                                                value: user.active,
                                                activeTrackColor: isAdmin
                                                    ? AppColors.success.withValues(alpha: 0.55)
                                                    : AppColors.success,
                                                activeColor: AppColors.surface,
                                                inactiveTrackColor: AppColors.borderStrong,
                                                inactiveThumbColor: AppColors.surface,
                                                onChanged: isAdmin ? null : (v) => onToggle(user, v),
                                              ),
                                            ),
                                          ),
                                          SizedBox(
                                            width: 168,
                                            child: Align(
                                              alignment: Alignment.centerRight,
                                              child: Wrap(
                                                spacing: 6,
                                                children: [
                                                  OutlinedButton(
                                                    onPressed: () => onEditApps(user),
                                                    style: OutlinedButton.styleFrom(
                                                      minimumSize: const Size(0, 34),
                                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                                      side: const BorderSide(color: AppColors.borderStrong),
                                                      foregroundColor: AppColors.text,
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius: BorderRadius.circular(8),
                                                      ),
                                                    ),
                                                    child: const Text(
                                                      'Apps',
                                                      style: TextStyle(
                                                        fontFamily: 'Inter',
                                                        fontSize: 13,
                                                        fontWeight: FontWeight.w600,
                                                      ),
                                                    ),
                                                  ),
                                                  OutlinedButton(
                                                    onPressed: () => onResetPin(user),
                                                    style: OutlinedButton.styleFrom(
                                                      minimumSize: const Size(0, 34),
                                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                                      side: const BorderSide(color: AppColors.borderStrong),
                                                      foregroundColor: AppColors.text,
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius: BorderRadius.circular(8),
                                                      ),
                                                    ),
                                                    child: const Text(
                                                      'PIN',
                                                      style: TextStyle(
                                                        fontFamily: 'Inter',
                                                        fontSize: 13,
                                                        fontWeight: FontWeight.w600,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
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
    );
  }
}

class _H extends StatelessWidget {
  const _H(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: AppColors.textSubtle,
      ),
    );
  }
}

class _CreateWaiterPanel extends StatelessWidget {
  const _CreateWaiterPanel({
    required this.name,
    required this.pin,
    required this.creating,
    required this.role,
    required this.onRole,
    required this.onCreate,
  });

  final TextEditingController name;
  final TextEditingController pin;
  final bool creating;
  final UserRole role;
  final ValueChanged<UserRole> onRole;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Create login',
            style: TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          const Text(
            'Role',
            style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textMuted),
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<UserRole>(
            value: role == UserRole.kitchen ? UserRole.kitchen : UserRole.waiter,
            items: const [
              DropdownMenuItem(value: UserRole.waiter, child: Text('Waiter')),
              DropdownMenuItem(value: UserRole.kitchen, child: Text('Kitchen')),
            ],
            onChanged: (v) {
              if (v != null) onRole(v);
            },
            decoration: InputDecoration(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Name',
            style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textMuted),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: name,
            maxLength: ValidationLimits.userName,
            decoration: InputDecoration(
              counterText: '',
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: AppColors.borderStrong),
              ),
            ),
            style: const TextStyle(fontFamily: 'Inter', fontSize: 15),
          ),
          const SizedBox(height: 16),
          Text(
            'PIN (${ValidationLimits.pinMin} to ${ValidationLimits.pinMax} digits)',
            style: const TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textMuted),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: pin,
            maxLength: ValidationLimits.pinMax,
            obscureText: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              counterText: '',
              hintText: '••••',
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: AppColors.borderStrong),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: AppColors.primary, width: 2),
              ),
            ),
            style: const TextStyle(fontFamily: 'Inter', fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 4),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              'Saved to the host and cached on every paired device, so the waiter can sign in even if Wi-Fi drops.',
              style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSubtle),
            ),
          ),
          const Spacer(),
          FilledButton(
            onPressed: creating ? null : onCreate,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 48),
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: creating
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Text(
                    role == UserRole.kitchen ? 'Create kitchen login' : 'Create waiter',
                    style: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w700),
                  ),
          ),
        ],
      ),
    );
  }
}