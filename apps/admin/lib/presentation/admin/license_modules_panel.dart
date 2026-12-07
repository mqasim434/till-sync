import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

/// Settings block: license summary, module catalog, import, devices.
class LicenseModulesPanel extends ConsumerStatefulWidget {
  const LicenseModulesPanel({super.key});

  @override
  ConsumerState<LicenseModulesPanel> createState() => _LicenseModulesPanelState();
}

class _LicenseModulesPanelState extends ConsumerState<LicenseModulesPanel> {
  List<Map<String, dynamic>> _devices = const [];
  bool _loadingDevices = false;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await ref.read(licenseProvider.notifier).refresh();
      await ref.read(modulesProvider.notifier).refresh();
      await _loadDevices();
    });
  }

  Future<void> _loadDevices() async {
    setState(() => _loadingDevices = true);
    try {
      final list = await ref.read(apiClientProvider).fetchDevices();
      if (!mounted) return;
      setState(() {
        _devices = list;
        _loadingDevices = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingDevices = false);
    }
  }

  Future<void> _importLicense() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final bytes = picked.files.first.bytes;
    if (bytes == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not read the license file')),
      );
      return;
    }
    setState(() => _importing = true);
    try {
      final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      final result = await ref.read(apiClientProvider).uploadLicense(json);
      ref.read(licenseProvider.notifier).replace(result.license);
      await ref.read(modulesProvider.notifier).refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.restartRequired
                ? 'License imported — restart the host to finish unlocking modules'
                : 'License imported · ${result.license.modules.length} modules',
          ),
        ),
      );
      await _loadDevices();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Import failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _revoke(String deviceId) async {
    try {
      await ref.read(apiClientProvider).revokeDevice(deviceId);
      await _loadDevices();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not revoke: $e')),
      );
    }
  }

  Future<void> _pairHallDisplay() async {
    try {
      final created = await ref.read(apiClientProvider).createDisplayPairingCode();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) {
          return AlertDialog(
            title: const Text('Pair hall display'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'On the TV enter this code, or scan the QR.',
                    style: TextStyle(fontFamily: 'Inter', fontSize: 14),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    created.code,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 44,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 8,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 16),
                  QrImageView(
                    data: created.qrPayload,
                    size: 200,
                    backgroundColor: Colors.white,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Expires ${created.expiresAt}',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Done'),
              ),
            ],
          );
        },
      );
      await _loadDevices();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not create pairing code: $e')),
      );
    }
  }

  String _stateLabel(LicenseLifecycle state) {
    return switch (state) {
      LicenseLifecycle.unlicensed => 'Not activated',
      LicenseLifecycle.active => 'Active',
      LicenseLifecycle.supportExpired => 'Support expired',
      LicenseLifecycle.trialExpired => 'Trial expired',
    };
  }

  String _moduleStateLabel(ModuleAvailability state) {
    return switch (state) {
      ModuleAvailability.active => 'Active',
      ModuleAvailability.notInLicense => 'Not in license',
      ModuleAvailability.reserved => 'Coming soon',
    };
  }

  @override
  Widget build(BuildContext context) {
    final license = ref.watch(licenseProvider);
    final modules = ref.watch(modulesProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                license.businessName ?? 'TillSync host',
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${_stateLabel(license.state)}'
                '${license.plan != null ? ' · ${license.plan}' : ''}'
                ' · ${license.devicesUsed}/${license.maxDevices} devices'
                '${license.licenseId != null ? ' · ${license.licenseId}' : ''}',
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _importing ? null : _importLicense,
                icon: _importing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.upload_file, size: 18),
                label: Text(_importing ? 'Importing…' : 'Import license file'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Modules',
          style: TsText.label.copyWith(color: AppColors.textMuted),
        ),
        const SizedBox(height: 8),
        if (modules.isEmpty)
          const Text(
            'Loading module catalog…',
            style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in modules)
                Container(
                  width: 180,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.name,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _moduleStateLabel(m.state),
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12,
                          color: m.isActive
                              ? AppColors.success
                              : AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        const SizedBox(height: 16),
        Row(
          children: [
            Text(
              'Devices',
              style: TsText.label.copyWith(color: AppColors.textMuted),
            ),
            const Spacer(),
            if (modules.any((m) => m.id == 'hall_display' && m.isActive) ||
                license.modules.contains('hall_display'))
              TextButton.icon(
                onPressed: _pairHallDisplay,
                icon: const Icon(Icons.tv, size: 18),
                label: const Text('Pair hall display'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (_loadingDevices)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_devices.isEmpty)
          const Text(
            'No devices registered yet.',
            style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
          )
        else
          for (final d in _devices)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${d['app'] ?? 'device'} · ${d['device_id']}',
                style: const TextStyle(fontFamily: 'Inter', fontSize: 13),
              ),
              subtitle: Text(
                d['revoked'] == true ? 'Revoked' : 'Last seen ${d['last_seen'] ?? '—'}',
                style: const TextStyle(fontFamily: 'Inter', fontSize: 12),
              ),
              trailing: d['revoked'] == true
                  ? null
                  : TextButton(
                      onPressed: () => _revoke(d['device_id'] as String),
                      child: const Text('Revoke'),
                    ),
            ),
      ],
    );
  }
}
