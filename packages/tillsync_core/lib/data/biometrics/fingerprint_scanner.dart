import 'package:flutter/material.dart';

import '../../domain/models/models.dart';

// Keep colours local so tillsync_core does not depend on tillsync_ui.
const _muted = Color(0xFF6A665C);
const _primary = Color(0xFFF2A541);

/// Captures fingerprint templates from a reader.
///
/// Default implementation is a guided simulation so attendance works before a
/// vendor SDK is wired. Replace [FingerprintScanner.instance] with a hardware
/// adapter (DigitalPersona / Mantra / ZKTeco, etc.) when available.
abstract class FingerprintScanner {
  static FingerprintScanner instance = SimulatedFingerprintScanner();

  Future<String?> captureForEnroll(
    BuildContext context, {
    required String employeeId,
    required String employeeName,
  });

  Future<String?> captureForIdentify(
    BuildContext context, {
    required List<Employee> enrolled,
  });
}

class SimulatedFingerprintScanner implements FingerprintScanner {
  static String templateForEmployee(String employeeId) => 'sim-fp:$employeeId';

  @override
  Future<String?> captureForEnroll(
    BuildContext context, {
    required String employeeId,
    required String employeeName,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Enroll fingerprint'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Place $employeeName\'s finger on the scanner.'),
            const SizedBox(height: 12),
            const Text(
              'No hardware SDK is configured yet — this saves a template slot for testing. Swap in your scanner SDK later without changing the staff screens.',
              style: TextStyle(color: _muted, fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Capture')),
        ],
      ),
    );
    if (confirmed != true) return null;
    await Future<void>.delayed(const Duration(milliseconds: 650));
    return templateForEmployee(employeeId);
  }

  @override
  Future<String?> captureForIdentify(
    BuildContext context, {
    required List<Employee> enrolled,
  }) async {
    if (enrolled.isEmpty) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('No fingerprints enrolled'),
          content: const Text('Enroll a staff fingerprint first from the Staff tab.'),
          actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        ),
      );
      return null;
    }

    final employeeId = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          title: const Text('Scan fingerprint'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.fingerprint, size: 64, color: _primary),
                const SizedBox(height: 12),
                const Text(
                  'Waiting for fingerprint reader…',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Hardware adapter not connected. Pick the staff member to simulate a match:',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _muted, fontSize: 13),
                ),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: enrolled.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final e = enrolled[i];
                      return ListTile(
                        leading: const Icon(Icons.fingerprint),
                        title: Text(e.name),
                        subtitle: Text(e.jobTitle?.isNotEmpty == true ? e.jobTitle! : 'Staff'),
                        onTap: () => Navigator.pop(context, e.id),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ],
        );
      },
    );
    if (employeeId == null) return null;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return templateForEmployee(employeeId);
  }
}
