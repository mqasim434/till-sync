import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api/api_client.dart';
import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../ui/theme/app_colors.dart';

class DayEndButton extends ConsumerStatefulWidget {
  const DayEndButton({super.key, this.compact = false});

  final bool compact;

  @override
  ConsumerState<DayEndButton> createState() => _DayEndButtonState();
}

class _DayEndButtonState extends ConsumerState<DayEndButton> {
  bool _busy = false;

  Future<void> _endDay() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('End business day?'),
          content: const Text(
            'Today’s orders will close. The next order will start from 1. '
            'Orders stay in history on the admin PC and host.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('End day'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      final session = ref.read(sessionProvider);
      final api = ref.read(apiClientProvider);
      final host = session.hostBaseUrl;
      if (host != null && host.isNotEmpty) api.setBaseUrl(host);
      final userId = session.userId;
      final role = session.role;
      if (userId != null && role != null) {
        api.setAuth(userId: userId, role: role.name);
      }
      await ref.read(businessDayProvider.notifier).endDay();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Business day ended. Next order starts from 1.')),
      );
    } catch (e) {
      if (!mounted) return;
      final msg = e is ApiException ? e.message : '$e';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not end day: $msg')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = ref.watch(sessionProvider).role == UserRole.admin;
    if (!isAdmin) return const SizedBox.shrink();

    return OutlinedButton(
      onPressed: _busy ? null : _endDay,
      style: OutlinedButton.styleFrom(
        minimumSize: Size(widget.compact ? 0 : 44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        side: const BorderSide(color: AppColors.borderStrong),
        foregroundColor: AppColors.text,
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: _busy
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Text(
              'Day end',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
    );
  }
}
