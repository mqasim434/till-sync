import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';
import '../../theme/tillsync_tokens.dart';
import '../shared_widgets/ui/ui.dart';
import 'admin_modules.dart';
import 'launcher_screen.dart';

class AdminShell extends ConsumerStatefulWidget {
  const AdminShell({super.key});

  @override
  ConsumerState<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends ConsumerState<AdminShell> {
  String? _openModuleId;
  bool _maximised = false;
  String _search = '';

  void _open(String id) {
    final module = moduleById(id);
    if (module == null || module.addOn) return;
    setState(() {
      _openModuleId = id;
      _maximised = false;
      _search = '';
    });
    ref.read(adminSectionProvider.notifier).state = module.section;
  }

  void _closeToLauncher() {
    setState(() {
      _openModuleId = null;
      _maximised = false;
      _search = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final module = _openModuleId == null ? null : moduleById(_openModuleId!);
    final size = MediaQuery.sizeOf(context);
    final compact = size.width < 1366;
    final insetH = _maximised ? 12.0 : (compact ? TsSize.windowInsetHCompact : TsSize.windowInsetH);
    final insetTop = _maximised ? 12.0 : TsSize.windowInsetTop;
    final insetBottom = _maximised ? 12.0 : TsSize.windowInsetBottom;

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          LauncherScreen(
            onOpenModule: _open,
            onLock: () => ref.read(sessionProvider.notifier).logout(),
          ),
          if (module != null)
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.fromLTRB(insetH, insetTop, insetH, insetBottom),
                child: AppWindow(
                  title: module.label,
                  icon: module.icon,
                  iconColor: module.color,
                  onMinimise: _closeToLauncher,
                  onMaximise: () => setState(() => _maximised = !_maximised),
                  onClose: _closeToLauncher,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (module.searchHint != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            TsSpace.windowPadH,
                            TsSpace.s12,
                            TsSpace.windowPadH,
                            0,
                          ),
                          child: SizedBox(
                            height: TsSize.inputHeight,
                            child: TextField(
                              onChanged: (v) => setState(() => _search = v),
                              style: TsText.body,
                              decoration: InputDecoration(
                                hintText: module.searchHint,
                                prefixIcon: const Icon(Icons.search, size: 18),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                filled: true,
                                fillColor: TsColors.surfaceRaised,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(TsRadius.input),
                                  borderSide: const BorderSide(color: TsColors.borderInput),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(TsRadius.input),
                                  borderSide: const BorderSide(color: TsColors.borderInput),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(TsRadius.input),
                                  borderSide: const BorderSide(color: TsColors.accent, width: 1.5),
                                ),
                              ),
                            ),
                          ),
                        ),
                      Expanded(child: module.builder(query: _search)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
