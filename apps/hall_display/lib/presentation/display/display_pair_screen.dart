import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

/// D-pad friendly 6-digit display pairing (no staff PIN).
class DisplayPairScreen extends ConsumerStatefulWidget {
  const DisplayPairScreen({super.key});

  @override
  ConsumerState<DisplayPairScreen> createState() => _DisplayPairScreenState();
}

class _DisplayPairScreenState extends ConsumerState<DisplayPairScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focus.requestFocus();
      _refreshLicense();
    });
  }

  Future<void> _refreshLicense() async {
    try {
      final session = ref.read(sessionProvider);
      final host = session.hostBaseUrl;
      if (host == null) return;
      final api = ref.read(apiClientProvider)..setBaseUrl(host);
      final license = await api.fetchLicense();
      ref.read(licenseProvider.notifier).replace(license);
      await ref.read(modulesProvider.notifier).refresh();
    } catch (_) {}
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _controller.text.trim();
    if (code.length != 6) {
      setState(() => _error = 'Enter the 6-digit code from Settings → Devices');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = ref.read(sessionProvider);
      final host = session.hostBaseUrl;
      if (host == null) throw ApiException('Host not paired');
      final prefs = ref.read(appPrefsProvider);
      final deviceId = prefs.ensureDeviceId();
      final api = ref.read(apiClientProvider)..setBaseUrl(host);
      final token = await api.pairHallDisplay(
        code: code,
        deviceId: deviceId,
        name: 'Hall display',
      );
      api.setDisplayToken(token);
      await ref.read(sessionProvider.notifier).setDisplayToken(token);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _appendDigit(String digit) {
    if (_controller.text.length >= 6) return;
    setState(() {
      _controller.text = '${_controller.text}$digit';
      _error = null;
    });
  }

  void _backspace() {
    if (_controller.text.isEmpty) return;
    setState(() {
      _controller.text = _controller.text.substring(0, _controller.text.length - 1);
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TsColors.kdsBg,
      body: TillWallpaper(
        child: Focus(
          autofocus: true,
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent) return KeyEventResult.ignored;
            final key = event.logicalKey;
            if (key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.select ||
                key == LogicalKeyboardKey.numpadEnter) {
              _submit();
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.backspace ||
                key == LogicalKeyboardKey.delete) {
              _backspace();
              return KeyEventResult.handled;
            }
            final label = key.keyLabel;
            if (label.length == 1 && RegExp(r'^\d$').hasMatch(label)) {
              _appendDigit(label);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Padding(
                padding: const EdgeInsets.all(40),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Pair hall display',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 36,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'On the counter PC open Settings → Devices → Pair hall display,\nthen enter the 6-digit code here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 18,
                        color: Colors.white70,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 32),
                    TextField(
                      controller: _controller,
                      focusNode: _focus,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 48,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 12,
                        color: Colors.white,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: '------',
                        hintStyle: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 48,
                          letterSpacing: 12,
                          color: Colors.white.withValues(alpha: 0.25),
                        ),
                        filled: true,
                        fillColor: const Color(0x22FFFFFF),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: TsColors.accent, width: 2),
                        ),
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          color: Color(0xFFFF8A80),
                        ),
                      ),
                    ],
                    const SizedBox(height: 28),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      alignment: WrapAlignment.center,
                      children: [
                        for (final d in ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'])
                          _PadKey(
                            label: d,
                            onPressed: _busy ? null : () => _appendDigit(d),
                          ),
                        _PadKey(
                          label: '⌫',
                          onPressed: _busy ? null : _backspace,
                        ),
                        _PadKey(
                          label: 'OK',
                          accent: true,
                          onPressed: _busy ? null : _submit,
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => ref.read(sessionProvider.notifier).clearHost(),
                      child: const Text(
                        'Change host',
                        style: TextStyle(color: Colors.white54, fontFamily: 'Inter'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PadKey extends StatelessWidget {
  const _PadKey({
    required this.label,
    this.onPressed,
    this.accent = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 72,
      height: 56,
      child: Material(
        color: accent ? TsColors.accent : const Color(0x22FFFFFF),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(12),
          focusColor: TsColors.accent.withValues(alpha: 0.35),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: accent ? TsColors.onAccent : Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
