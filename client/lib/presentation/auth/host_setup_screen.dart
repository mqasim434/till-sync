import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../ui/theme/app_colors.dart';
import '../shared_widgets/manual_host_screen.dart';

class HostSetupScreen extends ConsumerStatefulWidget {
  const HostSetupScreen({super.key});

  @override
  ConsumerState<HostSetupScreen> createState() => _HostSetupScreenState();
}

class _HostSetupScreenState extends ConsumerState<HostSetupScreen> {
  bool _searching = true;
  bool _manual = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _discover());
  }

  Future<void> _discover() async {
    setState(() {
      _searching = true;
      _manual = false;
    });
    try {
      try {
        final host = ref.read(hostProcessProvider);
        if (host.isDesktopHostMachine) {
          final ok = await host.ensureRunning();
          debugPrint(
            '[TillSync] Host ensureRunning=$ok error=${host.lastError} '
            'dir=${host.lastServerDir} node=${host.lastNodePath}',
          );
          if (ok) {
            final health = await ref.read(discoveryProvider).fetchHealth(host.localBaseUrl);
            if (health != null && health.ok) {
              await ref.read(sessionProvider.notifier).setHost(
                    host.localBaseUrl,
                    hostId: health.hostId,
                  );
              return;
            }
          }
        }
      } catch (e, st) {
        debugPrint('[TillSync] Host bootstrap error: $e\n$st');
      }

      final found = await ref.read(discoveryProvider).discover();
      if (!mounted) return;
      if (found != null) {
        final health = await ref.read(discoveryProvider).fetchHealth(found.baseUrl);
        if (health != null && health.ok) {
          await ref.read(sessionProvider.notifier).setHostEndpoint(
                HostEndpoint(
                  host: found.host,
                  port: found.port,
                  hostId: health.hostId ?? found.hostId,
                ),
              );
          return;
        }
      }
      setState(() {
        _searching = false;
        _manual = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _manual = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  const _BrandMark(),
                  const SizedBox(height: 28),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: _searching
                        ? const _SearchingBody()
                        : _manual
                            ? ManualHostScreen(
                                onConnected: () {},
                                onSearchAgain: _discover,
                              )
                            : const SizedBox.shrink(),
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

class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    return const Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _TBadge(size: 32, fontSize: 15),
        SizedBox(width: 10),
        Text(
          'TillSync',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.text,
          ),
        ),
      ],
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

class _SearchingBody extends StatelessWidget {
  const _SearchingBody();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Connect to your counter',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: AppColors.text,
          ),
        ),
        SizedBox(height: 6),
        Text(
          'This device needs to pair once with the TillSync host on the counter PC. It works without internet, on the same Wi-Fi.',
          style: TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppColors.textSubtle, height: 1.4),
        ),
        SizedBox(height: 22),
        Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.primary),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Searching this network…',
                style: TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppColors.textMuted),
              ),
            ),
          ],
        ),
        SizedBox(height: 22),
        Text(
          'On the counter PC itself, the host starts automatically.',
          style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSubtle),
        ),
      ],
    );
  }
}
