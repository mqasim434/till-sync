import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:tillsync_core/tillsync_core.dart';
import '../theme/tillsync_tokens.dart';
import '../widgets/ui/glass_panel.dart';
import '../widgets/ui/till_wallpaper.dart';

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
  String? _venueName;
  List<StaffUser> _staff = const [];
  String? _selectedUserId;

  static const _avatarPalette = [
    (Color(0xFFF2A541), Color(0xFF2A1A00)),
    (Color(0xFF5B8DEF), Color(0xFF0B1F44)),
    (Color(0xFF7ED3B2), Color(0xFF0B2E22)),
    (Color(0xFFE58AA8), Color(0xFF3D0D1E)),
    (Color(0xFFC4B5FD), Color(0xFF2E1065)),
    (Color(0xFFFCD34D), Color(0xFF451A03)),
  ];

  @override
  void initState() {
    super.initState();
    _name = TextEditingController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadVenue();
      _loadStaff();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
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

  Future<void> _loadStaff() async {
    try {
      final all = await ref.read(localDbProvider).listUsers();
      final filtered = all.where((u) {
        if (!u.active) return false;
        // Each app binary only offers its own role on the lock screen.
        if (isKitchenApp) return u.role == UserRole.kitchen;
        if (isWaiterApp) return u.role == UserRole.waiter;
        if (isAdminApp) return u.role == UserRole.admin;
        return roleAllowedOnDevice(
          isWaiterDevice: isWaiterDevice,
          isAdmin: u.role == UserRole.admin,
        );
      }).toList();
      if (!mounted) return;
      setState(() {
        _staff = filtered;
        if (_selectedUserId == null && filtered.isNotEmpty) {
          _selectUser(filtered.first);
        } else if (_selectedUserId != null &&
            filtered.every((u) => u.id != _selectedUserId)) {
          if (filtered.isNotEmpty) {
            _selectUser(filtered.first);
          } else {
            _selectedUserId = null;
            _name.clear();
          }
        }
      });
    } catch (_) {}
  }

  void _selectUser(StaffUser user) {
    setState(() {
      _selectedUserId = user.id;
      _name.text = user.name;
      _pin = '';
      _error = null;
    });
  }

  Future<void> _startSession({
    required String userId,
    required String name,
    required UserRole role,
    List<String>? allowedModules,
  }) async {
    if (isWaiterApp && role != UserRole.waiter) {
      throw _RoleNotAllowedOnDevice(isAdmin: role == UserRole.admin);
    }
    if (isKitchenApp && role != UserRole.kitchen) {
      throw _RoleNotAllowedOnDevice(isAdmin: role == UserRole.admin);
    }
    if (isAdminApp && role != UserRole.admin) {
      throw _RoleNotAllowedOnDevice(isAdmin: false);
    }
    if (!roleAllowedOnDevice(
      isWaiterDevice: isWaiterDevice,
      isAdmin: role == UserRole.admin,
    )) {
      throw _RoleNotAllowedOnDevice(isAdmin: role == UserRole.admin);
    }
    await ref.read(sessionProvider.notifier).login(
          userId: userId,
          name: name,
          role: role,
          allowedModules: allowedModules,
        );
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Enter your ${_appRoleLabel.toLowerCase()} name.');
      return;
    }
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
          allowedModules: result.allowedModules,
        );
        final products = await api.fetchProducts();
        await db.replaceCatalog(products);
        try {
          api.setAuth(userId: result.userId, role: result.role.name);
          final staff = await api.fetchLoginCache();
          await db.replaceUsers(staff);
        } catch (_) {}
        return;
      } on _RoleNotAllowedOnDevice {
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
          if (e is _RoleNotAllowedOnDevice) {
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
    if (_pin.length >= ValidationLimits.pinMin &&
        _pin.length == ValidationLimits.pinMin) {
      // Keep explicit submit via arrow; no auto-login (same as before).
    }
  }

  String get _appRoleLabel {
    if (isWaiterApp) return 'Waiter';
    if (isKitchenApp) return 'Kitchen';
    return 'Admin';
  }

  String get _appDeviceLabel {
    if (isWaiterApp) return isPhoneLayout(context) ? 'Waiter phone' : 'Waiter tablet';
    if (isKitchenApp) return 'Kitchen display';
    return 'Counter PC';
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final hostLabel = session.hostBaseUrl?.replaceFirst(RegExp(r'^https?://'), '') ?? 'host';
    final venue = (_venueName?.trim().isNotEmpty == true) ? _venueName!.trim() : 'TillSync';
    final now = DateTime.now();
    final clock = DateFormat('H:mm').format(now);
    final dateLabel = DateFormat('EEEE, d MMMM').format(now);
    final selectedName = _name.text.trim().isEmpty ? _appRoleLabel.toLowerCase() : _name.text.trim();
    final phone = isPhoneLayout(context);
    final topPadH = phone ? 16.0 : 32.0;
    final topPadV = phone ? 12.0 : 20.0;

    return Scaffold(
      body: TillWallpaper(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: topPadH, vertical: topPadV),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: TsColors.accent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'T',
                        style: TsText.h3.copyWith(color: TsColors.onAccent, fontSize: 14),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text('TillSync', style: TsText.h3.copyWith(color: Colors.white, fontSize: 16)),
                    const Spacer(),
                    Flexible(
                      child: _TopPill(
                        label: phone ? hostLabel : 'Host online · $hostLabel',
                        onTap: () {
                          ref.read(sessionProvider.notifier).clearHost();
                        },
                      ),
                    ),
                    if (isAdminApp) ...[
                      const SizedBox(width: 10),
                      const _TopPill(label: 'Printer ready'),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: phone ? 16 : 24),
                  child: Column(
                    children: [
                      SizedBox(height: phone ? 12 : 24),
                      Text(
                        clock,
                        style: phone
                            ? TsText.clock.copyWith(fontSize: 64)
                            : TsText.clock,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        dateLabel,
                        style: TsText.body.copyWith(
                          fontSize: phone ? 15 : 18,
                          color: TsColors.glassText2,
                        ),
                      ),
                      SizedBox(height: phone ? 12 : 16),
                      Text(
                        '$_appRoleLabel sign-in',
                        style: TsText.h2.copyWith(color: Colors.white, fontSize: phone ? 18 : 20),
                      ),
                      SizedBox(height: phone ? 20 : 28),
                      GlassPanel(
                        borderRadius: BorderRadius.circular(phone ? 22 : 28),
                        padding: EdgeInsets.all(phone ? 20 : 28),
                        child: SizedBox(
                          width: phone ? double.infinity : 380,
                          child: Column(
                            children: [
                              if (_staff.isNotEmpty)
                                Wrap(
                                  spacing: 14,
                                  runSpacing: 12,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    for (var i = 0; i < _staff.length; i++)
                                      _StaffAvatar(
                                        user: _staff[i],
                                        selected: _staff[i].id == _selectedUserId,
                                        colors: _avatarPalette[i % _avatarPalette.length],
                                        onTap: () => _selectUser(_staff[i]),
                                      ),
                                  ],
                                )
                              else
                                TextField(
                                  controller: _name,
                                  maxLength: ValidationLimits.userName,
                                  textCapitalization: TextCapitalization.words,
                                  style: TsText.body.copyWith(color: Colors.white),
                                  cursorColor: TsColors.accent,
                                  decoration: InputDecoration(
                                    hintText: '$_appRoleLabel name',
                                    hintStyle: TsText.body.copyWith(color: TsColors.glassText2),
                                    counterText: '',
                                    filled: true,
                                    fillColor: const Color(0x14FFFFFF),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(TsRadius.input),
                                      borderSide: const BorderSide(color: TsColors.glassBorder),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(TsRadius.input),
                                      borderSide: const BorderSide(color: TsColors.glassBorder),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(TsRadius.input),
                                      borderSide: const BorderSide(color: TsColors.accent),
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 18),
                              Text(
                                'Enter PIN for $selectedName',
                                style: TsText.body.copyWith(color: TsColors.glassText2),
                              ),
                              const SizedBox(height: 14),
                              _PinDots(pin: _pin),
                              const SizedBox(height: 18),
                              _LockKeypad(
                                busy: _busy,
                                onDigit: _digit,
                                onClear: () => setState(() {
                                  _pin = '';
                                  _error = null;
                                }),
                                onSubmit: _submit,
                              ),
                              if (_error != null) ...[
                                const SizedBox(height: 12),
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: TsText.caption.copyWith(color: const Color(0xFFF8D9D2)),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      Text(
                        '$venue · $_appDeviceLabel',
                        style: TsText.caption.copyWith(color: TsColors.glassText2),
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopPill extends StatelessWidget {
  const _TopPill({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0x1FFFFFFF),
        borderRadius: BorderRadius.circular(TsRadius.chip),
        border: Border.all(color: TsColors.glassBorder),
      ),
      child: Text(label, style: TsText.label.copyWith(color: Colors.white)),
    );
    if (onTap == null) return child;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(TsRadius.chip), child: child);
  }
}

class _StaffAvatar extends StatelessWidget {
  const _StaffAvatar({
    required this.user,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final StaffUser user;
  final bool selected;
  final (Color, Color) colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final initial = user.name.trim().isEmpty ? '?' : user.name.trim().characters.first.toUpperCase();
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(40),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.$1,
              border: selected ? Border.all(color: Colors.white, width: 3) : null,
            ),
            child: Text(
              initial,
              style: TsText.h2.copyWith(color: colors.$2, fontSize: 20),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            user.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TsText.label.copyWith(
              color: selected ? Colors.white : TsColors.glassText2,
            ),
          ),
        ],
      ),
    );
  }
}

class _PinDots extends StatelessWidget {
  const _PinDots({required this.pin});

  final String pin;

  @override
  Widget build(BuildContext context) {
    final count = pin.length < ValidationLimits.pinMin
        ? ValidationLimits.pinMin
        : pin.length.clamp(ValidationLimits.pinMin, ValidationLimits.pinMax);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(count, (i) {
        final filled = i < pin.length;
        return Container(
          width: 14,
          height: 14,
          margin: const EdgeInsets.symmetric(horizontal: 7),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: filled ? Colors.white : Colors.transparent,
            border: filled ? null : Border.all(color: const Color(0x99FFFFFF), width: 2),
          ),
        );
      }),
    );
  }
}

class _LockKeypad extends StatelessWidget {
  const _LockKeypad({
    required this.busy,
    required this.onDigit,
    required this.onClear,
    required this.onSubmit,
  });

  final bool busy;
  final ValueChanged<String> onDigit;
  final VoidCallback onClear;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    Widget key(String label, {VoidCallback? onTap, bool accent = false}) {
      return Material(
        color: accent ? TsColors.accent : const Color(0x14FFFFFF),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: busy
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap?.call();
                },
          borderRadius: BorderRadius.circular(14),
          child: Container(
            width: 72,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: accent ? null : Border.all(color: TsColors.glassBorder),
            ),
            child: accent
                ? (busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: TsColors.onAccent),
                      )
                    : const Icon(LucideIcons.arrowRight, color: TsColors.onAccent, size: 24))
                : Text(
                    label,
                    style: TextStyle(
                      fontFamily: TsText.spaceGrotesk,
                      fontSize: label == 'Clear' ? 14 : 22,
                      fontWeight: FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
          ),
        ),
      );
    }

    return Column(
      children: [
        for (final row in [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < row.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  key(row[i], onTap: () => onDigit(row[i])),
                ],
              ],
            ),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            key('Clear', onTap: onClear),
            const SizedBox(width: 10),
            key('0', onTap: () => onDigit('0')),
            const SizedBox(width: 10),
            key('', onTap: onSubmit, accent: true),
          ],
        ),
      ],
    );
  }
}

class _RoleNotAllowedOnDevice implements Exception {
  const _RoleNotAllowedOnDevice({required this.isAdmin});

  final bool isAdmin;

  String get message {
    if (isWaiterApp) {
      return 'Use a waiter account on this app. Admin signs in on the counter PC.';
    }
    if (isKitchenApp) {
      return 'Use a kitchen account on this app.';
    }
    return isAdmin
        ? 'Admin can only sign in on the counter PC. Use a waiter account on this device.'
        : 'Waiters can only sign in on phone or tablet. Use an admin account on this PC.';
  }
}