import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/models.dart';
import '../../domain/validation_limits.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';

class HallsTablesScreen extends ConsumerStatefulWidget {
  const HallsTablesScreen({super.key});

  @override
  ConsumerState<HallsTablesScreen> createState() => _HallsTablesScreenState();
}

class _HallsTablesScreenState extends ConsumerState<HallsTablesScreen> {
  bool _loading = true;
  String? _selectedHallId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      final floor = await ref.read(apiClientProvider).fetchFloor();
      ref.read(floorPlanProvider.notifier).replace(floor);
      if (!mounted) return;
      setState(() {
        _selectedHallId ??= floor.halls.isEmpty ? null : floor.halls.first.id;
        if (_selectedHallId != null && floor.halls.every((h) => h.id != _selectedHallId)) {
          _selectedHallId = floor.halls.isEmpty ? null : floor.halls.first.id;
        }
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _applyFloor(FloorPlan floor) async {
    ref.read(floorPlanProvider.notifier).replace(floor);
    setState(() {
      _selectedHallId ??= floor.halls.isEmpty ? null : floor.halls.first.id;
      if (_selectedHallId != null && floor.halls.every((h) => h.id != _selectedHallId)) {
        _selectedHallId = floor.halls.isEmpty ? null : floor.halls.first.id;
      }
    });
  }

  Future<void> _addHall() async {
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add hall'),
        content: TextField(
          controller: name,
          autofocus: true,
          maxLength: ValidationLimits.hallName,
          decoration: const InputDecoration(
            labelText: 'Hall name',
            hintText: 'e.g. Main Hall',
            counterText: '',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    try {
      final floor = await ref.read(apiClientProvider).createHall(name.text.trim());
      await _applyFloor(floor);
      Hall? created;
      for (final h in floor.halls) {
        if (h.name.toLowerCase() == name.text.trim().toLowerCase()) {
          created = h;
          break;
        }
      }
      setState(() => _selectedHallId = created?.id ?? (floor.halls.isEmpty ? null : floor.halls.last.id));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not add hall: $e')));
    }
  }

  Future<void> _renameHall(Hall hall) async {
    final name = TextEditingController(text: hall.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename hall'),
        content: TextField(
          controller: name,
          autofocus: true,
          maxLength: ValidationLimits.hallName,
          decoration: const InputDecoration(labelText: 'Hall name', counterText: ''),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    try {
      await _applyFloor(await ref.read(apiClientProvider).patchHall(hall.id, {'name': name.text.trim()}));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not rename: $e')));
    }
  }

  Future<void> _toggleHall(Hall hall) async {
    try {
      await _applyFloor(await ref.read(apiClientProvider).patchHall(hall.id, {'active': !hall.active}));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Update failed: $e')));
    }
  }

  Future<void> _deleteHall(Hall hall) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete hall?'),
        content: Text('Delete "${hall.name}" and all of its tables?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _applyFloor(await ref.read(apiClientProvider).deleteHall(hall.id));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not delete: $e')));
    }
  }

  Future<void> _addTable(String hallId) async {
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add table'),
        content: TextField(
          controller: name,
          autofocus: true,
          maxLength: ValidationLimits.diningTableName,
          decoration: const InputDecoration(
            labelText: 'Table name / number',
            hintText: 'e.g. 12',
            counterText: '',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    try {
      await _applyFloor(await ref.read(apiClientProvider).createTable(hallId: hallId, name: name.text.trim()));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not add table: $e')));
    }
  }

  Future<void> _toggleTable(DiningTable table) async {
    try {
      await _applyFloor(await ref.read(apiClientProvider).patchTable(table.id, {'active': !table.active}));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Update failed: $e')));
    }
  }

  Future<void> _deleteTable(DiningTable table) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete table?'),
        content: Text('Remove table "${table.name}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _applyFloor(await ref.read(apiClientProvider).deleteTable(table.id));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not delete: $e')));
    }
  }

  Future<void> _makeTableFree(DiningTable table) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Make table free?'),
        content: Text(
          'Release table "${table.name}" from its open order? The order stays — only the table becomes available again.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Make free')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _applyFloor(await ref.read(apiClientProvider).releaseTable(table.id));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Table ${table.name} is free')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not free table: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final floor = ref.watch(floorPlanProvider);
    final halls = floor.halls;
    Hall? selected;
    for (final h in halls) {
      if (h.id == _selectedHallId) {
        selected = h;
        break;
      }
    }
    selected ??= halls.isEmpty ? null : halls.first;
    final tables = selected == null ? <DiningTable>[] : floor.tablesForHall(selected.id, activeOnly: false);

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Halls & Tables', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w700, letterSpacing: -0.72)),
                    SizedBox(height: 8),
                    Text(
                      'Organize dining areas. Occupied tables are locked while a dine-in order is open.',
                      style: TextStyle(color: TillColors.muted, fontSize: 16),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(onPressed: _loading ? null : _refresh, icon: const Icon(Icons.refresh, size: 16), label: const Text('Refresh')),
              const SizedBox(width: 8),
              FilledButton.icon(onPressed: _addHall, icon: const Icon(Icons.add, size: 16), label: const Text('Add hall')),
            ],
          ),
          const SizedBox(height: 20),
          if (_loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (halls.isEmpty)
            const Expanded(child: Center(child: Text('No halls yet. Add a hall to start.', style: TextStyle(color: TillColors.muted))))
          else
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 280,
                    child: Card(
                      child: ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: halls.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, i) {
                          final hall = halls[i];
                          final selectedHall = hall.id == selected?.id;
                          final tableCount = floor.tables.where((t) => t.hallId == hall.id).length;
                          final busy = floor.tables.where((t) => t.hallId == hall.id && t.occupied).length;
                          return Material(
                            color: selectedHall ? TillColors.primary.withValues(alpha: 0.08) : Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            child: ListTile(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(color: selectedHall ? TillColors.primary : const Color(0x80C6C6CD)),
                              ),
                              title: Text(hall.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text(
                                hall.active
                                    ? '$tableCount tables · $busy busy'
                                    : 'Inactive · $tableCount tables',
                                style: TextStyle(color: hall.active ? TillColors.muted : TillColors.danger, fontSize: 12),
                              ),
                              onTap: () => setState(() => _selectedHallId = hall.id),
                              trailing: PopupMenuButton<String>(
                                onSelected: (v) {
                                  if (v == 'rename') _renameHall(hall);
                                  if (v == 'toggle') _toggleHall(hall);
                                  if (v == 'delete') _deleteHall(hall);
                                },
                                itemBuilder: (_) => [
                                  const PopupMenuItem(value: 'rename', child: Text('Rename')),
                                  PopupMenuItem(value: 'toggle', child: Text(hall.active ? 'Mark inactive' : 'Mark active')),
                                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                            child: Row(
                              children: [
                                Text(
                                  selected?.name ?? 'Tables',
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
                                ),
                                const Spacer(),
                                FilledButton.tonalIcon(
                                  onPressed: selected == null ? null : () => _addTable(selected!.id),
                                  icon: const Icon(Icons.add, size: 16),
                                  label: const Text('Add table'),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1),
                          Expanded(
                            child: tables.isEmpty
                                ? const Center(child: Text('No tables in this hall', style: TextStyle(color: TillColors.muted)))
                                : GridView.builder(
                                    padding: const EdgeInsets.all(16),
                                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                                      maxCrossAxisExtent: 180,
                                      mainAxisSpacing: 12,
                                      crossAxisSpacing: 12,
                                      childAspectRatio: 1.35,
                                    ),
                                    itemCount: tables.length,
                                    itemBuilder: (context, i) {
                                      final table = tables[i];
                                      final color = !table.active
                                          ? TillColors.muted
                                          : table.occupied
                                              ? TillColors.danger
                                              : const Color(0xFF047857);
                                      return Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: color.withValues(alpha: 0.08),
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(color: color.withValues(alpha: 0.35)),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Text(table.name, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: color)),
                                                const Spacer(),
                                                PopupMenuButton<String>(
                                                  onSelected: (v) {
                                                    if (v == 'toggle') _toggleTable(table);
                                                    if (v == 'free') _makeTableFree(table);
                                                    if (v == 'delete') _deleteTable(table);
                                                  },
                                                  itemBuilder: (_) => [
                                                    PopupMenuItem(
                                                      value: 'toggle',
                                                      child: Text(table.active ? 'Mark unavailable' : 'Mark available'),
                                                    ),
                                                    if (table.occupied)
                                                      const PopupMenuItem(
                                                        value: 'free',
                                                        child: Text('Make free'),
                                                      ),
                                                    const PopupMenuItem(value: 'delete', child: Text('Delete')),
                                                  ],
                                                ),
                                              ],
                                            ),
                                            const Spacer(),
                                            Text(
                                              !table.active
                                                  ? 'Unavailable'
                                                  : table.occupied
                                                      ? 'Occupied'
                                                      : 'Available',
                                              style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13),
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
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
