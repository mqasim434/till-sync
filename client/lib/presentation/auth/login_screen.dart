import 'package:bcrypt/bcrypt.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../device.dart';
import '../../domain/models/models.dart';
import '../../domain/validation_limits.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';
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

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: isWaiterDevice ? '' : 'Admin');
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _startSession({
    required String userId,
    required String name,
    required UserRole role,
  }) async {
    if (isWaiterDevice && role == UserRole.admin) {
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
    if (_pin.length < ValidationLimits.pinMin || _pin.length > ValidationLimits.pinMax) {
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
    if (local == null || !local.active || local.pinHash == null) return false;
    final ok = BCrypt.checkpw(_pin, local.pinHash!);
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TillColors.canvas,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppLogo.hero(heroTag: 'app-logo'),
                  const SizedBox(height: 16),
                  Text(
                    isWaiterDevice ? 'Waiter sign in' : 'Enter your staff name and PIN',
                    style: const TextStyle(color: TillColors.muted),
                  ),
                  if (!isWaiterDevice) ...[
                    const SizedBox(height: 8),
                    const Text('Default: Admin  ·  PIN 1234', style: TextStyle(color: TillColors.muted, fontSize: 13)),
                  ],
                  const SizedBox(height: 24),
                  TextField(
                    controller: _name,
                    textInputAction: TextInputAction.next,
                    maxLength: ValidationLimits.userName,
                    decoration: InputDecoration(
                      labelText: isWaiterDevice ? 'Waiter name' : 'Name',
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(ValidationLimits.pinMax, (i) {
                      final filled = i < _pin.length;
                      return Container(
                        width: 12,
                        height: 12,
                        margin: const EdgeInsets.symmetric(horizontal: 5),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: filled ? TillColors.primary : Colors.transparent,
                          border: Border.all(color: TillColors.primary),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '${ValidationLimits.pinMin}–${ValidationLimits.pinMax} digits · tap Sign in',
                    style: TextStyle(color: TillColors.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 16),
                  _Keypad(
                    onDigit: _digit,
                    onBack: () {
                      if (_pin.isEmpty) return;
                      setState(() => _pin = _pin.substring(0, _pin.length - 1));
                    },
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: TillColors.danger)),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Sign in'),
                  ),
                  TextButton(
                    onPressed: () => ref.read(sessionProvider.notifier).clearHost(),
                    child: const Text('Change host'),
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

class _Keypad extends StatelessWidget {
  const _Keypad({required this.onDigit, required this.onBack});

  final ValueChanged<String> onDigit;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '', '0', '⌫'];
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.6,
      children: [
        for (final key in keys)
          if (key.isEmpty)
            const SizedBox.shrink()
          else
            TextButton(
              onPressed: () {
                HapticFeedback.selectionClick();
                if (key == '⌫') {
                  onBack();
                } else {
                  onDigit(key);
                }
              },
              child: Text(key, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: TillColors.text)),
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
