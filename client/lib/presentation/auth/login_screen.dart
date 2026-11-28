import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../device.dart';
import '../../domain/models/models.dart';
import '../../domain/pin_auth.dart';
import '../../domain/validation_limits.dart';
import '../../providers.dart';
import '../../ui/theme/app_colors.dart';
import '../shared_widgets/app_logo.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  late final TextEditingController _name;
  String _pin = '';
  String? _error;
  bool _busy = false;
  bool _otherName = false;
  List<StaffUser> _users = const [];
  String? _venueName;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: isWaiterDevice ? '' : 'Admin');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadUsers();
      _loadVenue();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    try {
      final local = await ref.read(localDbProvider).listUsers();
      if (!mounted) return;
      setState(() {
        _users = local.where((u) => u.active).toList()
          ..sort((a, b) {
            if (a.role == UserRole.admin && b.role != UserRole.admin) return -1;
            if (b.role == UserRole.admin && a.role != UserRole.admin) return 1;
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });
      });
    } catch (_) {}
  }

  Future<void> _loadVenue() async {
    try {
      final host = ref.read(sessionProvider).hostBaseUrl;
      if (host == null) return;
      final api = ref.read(apiClientProvider)..setBaseUrl(host);
      final settings = await api.fetchSettings();
      if (!mounted) return;
      setState(() => _venueName = settings.restaurantName);
    } catch (_) {}
  }

  Future<void> _startSession({
    required String userId,
    required String name,
    required UserRole role,
  }) async {
    if (!adminAllowedOnDevice(
      isWaiterDevice: isWaiterDevice,
      isAdmin: role == UserRole.admin,
    )) {
      throw const _AdminOnWaiterDevice();
    }
    await ref.read(sessionProvider.notifier).login(
          userId: userId,
          name: name,
          role: role,
        );
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!isValidPin(_pin)) {
      setState(() => _error = 'Enter a ${ValidationLimits.pinMin}–${ValidationLimits.pinMax} digit PIN.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(apiClientProvider);
    final db = ref.read(localDbProvider);
    final host = ref.read(sessionProvider).hostBaseUrl;
    try {
      if (host != null) api.setBaseUrl(host);
      try {
        final result = await api.login(name: _name.text.trim(), pin: _pin);
        await _startSession(
          userId: result.userId,
          name: result.name,
          role: result.role,
        );
        final products = await api.fetchProducts();
        await db.replaceCatalog(products);
        try {
          api.setAuth(userId: result.userId, role: result.role.name);
          final staff = await api.fetchLoginCache();
          await db.replaceUsers(staff);
        } catch (_) {}
        return;
      } on _AdminOnWaiterDevice {
        rethrow;
      } on DioException catch (err) {
        if (_isUnreachable(err)) {
          final local = await _tryOffline();
          if (local) return;
          throw StateError(
            'Can’t reach the host${host == null ? '' : ' at $host'}. '
            'On the counter PC the app should start the host automatically — wait a few seconds and retry, '
            'or open Settings / Change host.',
          );
        }
        final status = err.response?.statusCode;
        if (status == 401) {
          throw StateError('Invalid name or PIN.');
        }
        final local = await _tryOffline();
        if (local) return;
        throw StateError('Invalid name or PIN.');
      } catch (_) {
        final local = await _tryOffline();
        if (local) return;
        rethrow;
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          if (e is _AdminOnWaiterDevice) {
            _error = e.message;
          } else if (e is StateError) {
            _error = e.message;
          } else {
            _error = 'Invalid name or PIN. Try again, or check the host connection.';
          }
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _tryOffline() async {
    final local = await ref.read(localDbProvider).findUserByName(_name.text.trim());
    if (local == null) return false;
    final ok = verifyCachedPin(
      pin: _pin,
      pinHash: local.pinHash,
      active: local.active,
    );
    if (!ok) return false;
    await _startSession(
      userId: local.id,
      name: local.name,
      role: local.role,
    );
    return true;
  }

  bool _isUnreachable(DioException err) {
    return err.type == DioExceptionType.connectionTimeout ||
        err.type == DioExceptionType.connectionError ||
        err.type == DioExceptionType.receiveTimeout ||
        err.response == null;
  }

  void _digit(String d) {
    if (_pin.length >= ValidationLimits.pinMax) return;
    setState(() {
      _pin += d;
      _error = null;
    });
  }

  void _selectUser(StaffUser user) {
    setState(() {
      _otherName = false;
      _name.text = user.name;
      _pin = '';
      _error = null;
    });
  }

  void _selectOther() {
    setState(() {
      _otherName = true;
      if (!isWaiterDevice && _name.text.trim().toLowerCase() == 'admin') {
        _name.clear();
      }
      _pin = '';
      _error = null;
    });
  }

  List<StaffUser> get _chipUsers {
    if (isWaiterDevice) {
      return _users.where((u) => u.role == UserRole.waiter).toList();
    }
    return _users;
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final hostLabel = session.hostBaseUrl?.replaceFirst(RegExp(r'^https?://'), '') ?? 'host';
    final venue = (_venueName?.trim().isNotEmpty == true) ? _venueName!.trim() : 'TillSync';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 860;
          final form = _SignInForm(
            name: _name,
            pin: _pin,
            error: _error,
            busy: _busy,
            otherName: _otherName,
            users: _chipUsers,
            onSelectUser: _selectUser,
            onSelectOther: _selectOther,
            onDigit: _digit,
            onClear: () => setState(() {
              _pin = '';
              _error = null;
            }),
            onBack: () {
              if (_pin.isEmpty) return;
              setState(() => _pin = _pin.substring(0, _pin.length - 1));
            },
            onSubmit: _submit,
            onNameChanged: () => setState(() {}),
          );

          if (!wide) {
            return SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: Column(
                      children: [
                        _HostStatus(
                          hostLabel: hostLabel,
                          onChangeHost: () => ref.read(sessionProvider.notifier).clearHost(),
                          compact: true,
                        ),
                        const SizedBox(height: 24),
                        form,
                      ],
                    ),
                  ),
                ),
              ),
            );
          }

          return Row(
            children: [
              Expanded(
                flex: 5,
                child: _LoginAside(
                  venueName: venue,
                  hostLabel: hostLabel,
                  onChangeHost: () => ref.read(sessionProvider.notifier).clearHost(),
                ),
              ),
              Expanded(
                flex: 6,
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 380),
                      child: form,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LoginAside extends StatelessWidget {
  const _LoginAside({
    required this.venueName,
    required this.hostLabel,
    required this.onChangeHost,
  });

  final String venueName;
  final String hostLabel;
  final VoidCallback onChangeHost;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.ink,
      padding: const EdgeInsets.all(48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              _TBadge(size: 28, fontSize: 13),
              SizedBox(width: 10),
              Text(
                'TillSync',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.surface,
                ),
              ),
            ],
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const AppLogo.hero(heroTag: 'app-logo'),
                const SizedBox(height: 20),
                Text(
                  venueName,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 36,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.72,
                    color: AppColors.surface,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  isWaiterDevice
                      ? 'Waiter tablet. Place orders offline — they sync when the host is back.'
                      : 'Counter terminal. Orders, bills and sales stay on this network, even without internet.',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 15,
                    color: AppColors.surface.withValues(alpha: 0.72),
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          _HostStatus(hostLabel: hostLabel, onChangeHost: onChangeHost, dark: true),
        ],
      ),
    );
  }
}

class _HostStatus extends StatelessWidget {
  const _HostStatus({
    required this.hostLabel,
    required this.onChangeHost,
    this.dark = false,
    this.compact = false,
  });

  final String hostLabel;
  final VoidCallback onChangeHost;
  final bool dark;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final muted = dark ? AppColors.surface.withValues(alpha: 0.72) : AppColors.textSubtle;
    return Container(
      padding: EdgeInsets.only(top: dark ? 18 : 0),
      decoration: dark
          ? BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.surface.withValues(alpha: 0.12))),
            )
          : null,
      child: Row(
        children: [
          const Icon(Icons.circle, size: 8, color: AppColors.success),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              compact ? 'Host $hostLabel' : 'Connected to host $hostLabel',
              style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: muted),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: onChangeHost,
            style: TextButton.styleFrom(
              foregroundColor: dark ? AppColors.warning : AppColors.primary,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: const Text(
              'Change host',
              style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _TBadge extends StatelessWidget {
  const _TBadge({required this.size, required this.fontSize});

  final double size;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Text(
        'T',
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          color: AppColors.surface,
        ),
      ),
    );
  }
}

class _SignInForm extends StatelessWidget {
  const _SignInForm({
    required this.name,
    required this.pin,
    required this.error,
    required this.busy,
    required this.otherName,
    required this.users,
    required this.onSelectUser,
    required this.onSelectOther,
    required this.onDigit,
    required this.onClear,
    required this.onBack,
    required this.onSubmit,
    required this.onNameChanged,
  });

  final TextEditingController name;
  final String pin;
  final String? error;
  final bool busy;
  final bool otherName;
  final List<StaffUser> users;
  final ValueChanged<StaffUser> onSelectUser;
  final VoidCallback onSelectOther;
  final ValueChanged<String> onDigit;
  final VoidCallback onClear;
  final VoidCallback onBack;
  final VoidCallback onSubmit;
  final VoidCallback onNameChanged;

  bool _isSelected(StaffUser u) => !otherName && name.text.trim().toLowerCase() == u.name.toLowerCase();

  @override
  Widget build(BuildContext context) {
    final dotCount = pin.length < ValidationLimits.pinMin ? ValidationLimits.pinMin : pin.length.clamp(ValidationLimits.pinMin, ValidationLimits.pinMax);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Sign in',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 26,
            fontWeight: FontWeight.w700,
            color: AppColors.text,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Pick your name, then enter your PIN.',
          style: TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppColors.textSubtle),
        ),
        const SizedBox(height: 22),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final u in users)
              _UserChip(
                label: u.name,
                selected: _isSelected(u),
                onTap: () => onSelectUser(u),
              ),
            _UserChip(
              label: 'Other name…',
              selected: otherName,
              onTap: onSelectOther,
            ),
          ],
        ),
        if (otherName || users.isEmpty) ...[
          const SizedBox(height: 14),
          TextField(
            controller: name,
            textInputAction: TextInputAction.next,
            maxLength: ValidationLimits.userName,
            onChanged: (_) => onNameChanged(),
            decoration: InputDecoration(
              labelText: isWaiterDevice ? 'Waiter name' : 'Name',
              counterText: '',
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
            style: const TextStyle(fontFamily: 'Inter'),
          ),
        ],
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(dotCount, (i) {
            final filled = i < pin.length;
            return Container(
              width: 16,
              height: 16,
              margin: const EdgeInsets.symmetric(horizontal: 7),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: filled ? AppColors.text : Colors.transparent,
                border: filled ? null : Border.all(color: AppColors.borderStrong, width: 2),
              ),
            );
          }),
        ),
        const SizedBox(height: 18),
        _Keypad(onDigit: onDigit, onBack: onBack, onClear: onClear),
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(
            error!,
            textAlign: TextAlign.center,
            style: const TextStyle(fontFamily: 'Inter', color: AppColors.danger),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: busy ? null : onSubmit,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 52),
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text(
                  'Sign in',
                  style: TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w700),
                ),
        ),
        const SizedBox(height: 12),
        const Text(
          'PIN is ${ValidationLimits.pinMin} to ${ValidationLimits.pinMax} digits. If the host is unreachable, your last saved PIN still works on this device.',
          textAlign: TextAlign.center,
          style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSubtle),
        ),
      ],
    );
  }
}

class _UserChip extends StatelessWidget {
  const _UserChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColors.text : AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: selected ? AppColors.text : AppColors.borderStrong),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: selected ? AppColors.surface : AppColors.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class _Keypad extends StatelessWidget {
  const _Keypad({
    required this.onDigit,
    required this.onBack,
    required this.onClear,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBack;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', 'Clear', '0', '⌫'];
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.55,
      children: [
        for (final key in keys)
          Material(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                if (key == 'Clear') {
                  onClear();
                } else if (key == '⌫') {
                  onBack();
                } else {
                  onDigit(key);
                }
              },
              borderRadius: BorderRadius.circular(14),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: key == '⌫'
                    ? const Icon(Icons.backspace_outlined, size: 22, color: AppColors.textMuted)
                    : Text(
                        key,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: key == 'Clear' ? 14 : 24,
                          fontWeight: FontWeight.w600,
                          color: key == 'Clear' ? AppColors.textMuted : AppColors.text,
                        ),
                      ),
              ),
            ),
          ),
      ],
    );
  }
}

class _AdminOnWaiterDevice implements Exception {
  const _AdminOnWaiterDevice();

  String get message =>
      'This tablet is for waiters only. Sign in with a waiter account, or use the desktop app as admin.';
}
