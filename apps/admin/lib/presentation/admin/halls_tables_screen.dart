import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

class HallsTablesScreen extends ConsumerStatefulWidget {
  const HallsTablesScreen({super.key, this.query = ''});

  final String query;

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

  Order? _orderFor(DiningTable table, List<Order> orders) {
    final id = table.occupiedByOrderId;
    if (id == null || id.isEmpty) return null;
    for (final o in orders) {
      if (o.id == id) return o;
    }
    return null;
  }

  String _orderStatusLabel(Order order) {
    if (order.isCancelled) return 'Cancelled';
    if (order.isPaid) return 'Paid';
    if (order.isBillPrinted) return 'Billed, unpaid';
    final kitchenOn = ref.read(modulesProvider.notifier).isActive('kitchen');
    if (kitchenOn) {
      switch (order.kitchenStatus) {
        case KitchenStatus.queued:
          return 'Kitchen · New';
        case KitchenStatus.preparing:
          return 'Preparing';
        case KitchenStatus.ready:
          return 'Ready to serve';
        case KitchenStatus.served:
          break;
      }
    }
    return 'Open';
  }

  String _elapsed(Order order) {
    final created = DateTime.tryParse(order.createdAt)?.toLocal();
    if (created == null) return '';
    final mins = DateTime.now().difference(created).inMinutes;
    if (mins < 1) return 'just now';
    if (mins < 60) return '$mins min';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  ButtonStyle get _outlineBtn => OutlinedButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        side: const BorderSide(color: AppColors.borderStrong),
        foregroundColor: AppColors.text,
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      );

  @override
  Widget build(BuildContext context) {
    final floor = ref.watch(floorPlanProvider);
    final currency = ref.watch(currencyProvider);
    final orders = ref.watch(ordersProvider).maybeWhen(data: (v) => v, orElse: () => <Order>[]);
    final q = widget.query.trim().toLowerCase();

    var halls = floor.halls.toList();
    if (q.isNotEmpty) {
      halls = halls.where((h) {
        if (h.name.toLowerCase().contains(q)) return true;
        return floor.tables.any(
          (t) => t.hallId == h.id && t.name.toLowerCase().contains(q),
        );
      }).toList();
    }

    Hall? selected;
    for (final h in halls) {
      if (h.id == _selectedHallId) {
        selected = h;
        break;
      }
    }
    selected ??= halls.isEmpty ? null : halls.first;

    var tables = selected == null ? <DiningTable>[] : floor.tablesForHall(selected.id, activeOnly: false);
    if (q.isNotEmpty && selected != null && !selected.name.toLowerCase().contains(q)) {
      tables = tables.where((t) => t.name.toLowerCase().contains(q)).toList();
    }

    final occupiedCount = tables.where((t) => t.active && t.occupied).length;
    final freeCount = tables.where((t) => t.active && !t.occupied).length;
    final inactiveCount = tables.where((t) => !t.active).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Tables',
          subtitle: 'Occupied tables stay locked while a dine-in order is open.',
          actions: [
            OutlinedButton(
              onPressed: _loading ? null : _refresh,
              style: _outlineBtn,
              child: const Text('Refresh', style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600)),
            ),
            OutlinedButton(
              onPressed: _addHall,
              style: _outlineBtn,
              child: const Text('+ Add hall', style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600)),
            ),
            FilledButton(
              onPressed: selected == null ? null : () => _addTable(selected!.id),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.surface,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('+ Add table', style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : halls.isEmpty && q.isEmpty
                    ? const Center(
                        child: Text(
                          'No halls yet. Add a hall to start.',
                          style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                        ),
                      )
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final wide = constraints.maxWidth >= 720;
                          final hallNav = _HallNav(
                            halls: halls,
                            floor: floor,
                            selectedId: selected?.id,
                            onSelect: (id) => setState(() => _selectedHallId = id),
                            onNewHall: _addHall,
                            onRename: _renameHall,
                            onToggle: _toggleHall,
                            onDelete: _deleteHall,
                          );
                          final panel = _HallPanel(
                            hall: selected,
                            tables: tables,
                            occupiedCount: occupiedCount,
                            freeCount: freeCount,
                            inactiveCount: inactiveCount,
                            currency: currency,
                            orderFor: (t) => _orderFor(t, orders),
                            statusLabel: _orderStatusLabel,
                            elapsed: _elapsed,
                            onRenameHall: selected == null ? null : () => _renameHall(selected!),
                            onToggleTable: _toggleTable,
                            onDeleteTable: _deleteTable,
                            onMakeFree: _makeTableFree,
                            onViewOrder: () {
                              ref.read(adminSectionProvider.notifier).state = AdminSection.orders;
                            },
                            onNewOrder: () {
                              ref.read(adminSectionProvider.notifier).state = AdminSection.menu;
                            },
                          );

                          if (!wide) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(height: 160, child: hallNav),
                                const SizedBox(height: 16),
                                Expanded(child: panel),
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(width: 260, child: hallNav),
                              const SizedBox(width: 16),
                              Expanded(child: panel),
                            ],
                          );
                        },
                      ),
          ),
        ),
      ],
    );
  }
}

class _HallNav extends StatelessWidget {
  const _HallNav({
    required this.halls,
    required this.floor,
    required this.selectedId,
    required this.onSelect,
    required this.onNewHall,
    required this.onRename,
    required this.onToggle,
    required this.onDelete,
  });

  final List<Hall> halls;
  final FloorPlan floor;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final VoidCallback onNewHall;
  final ValueChanged<Hall> onRename;
  final ValueChanged<Hall> onToggle;
  final ValueChanged<Hall> onDelete;

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        for (final hall in halls) ...[
          _HallTile(
            hall: hall,
            selected: hall.id == selectedId,
            tableCount: floor.tables.where((t) => t.hallId == hall.id).length,
            occupiedCount: floor.tables.where((t) => t.hallId == hall.id && t.occupied).length,
            onTap: () => onSelect(hall.id),
            onRename: () => onRename(hall),
            onToggle: () => onToggle(hall),
            onDelete: () => onDelete(hall),
          ),
          const SizedBox(height: 8),
        ],
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onNewHall,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.borderStrong),
              ),
              child: const Text(
                '+ New hall',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HallTile extends StatelessWidget {
  const _HallTile({
    required this.hall,
    required this.selected,
    required this.tableCount,
    required this.occupiedCount,
    required this.onTap,
    required this.onRename,
    required this.onToggle,
    required this.onDelete,
  });

  final Hall hall;
  final bool selected;
  final int tableCount;
  final int occupiedCount;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: EdgeInsets.fromLTRB(selected ? 12 : 13, selected ? 10 : 11, 4, selected ? 10 : 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? AppColors.text : AppColors.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hall.name,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: hall.active ? AppColors.text : AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text.rich(
                      TextSpan(
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12,
                          color: AppColors.textSubtle,
                        ),
                        children: [
                          TextSpan(text: '$tableCount tables'),
                          if (!hall.active)
                            const TextSpan(text: ' · inactive')
                          else if (occupiedCount > 0) ...[
                            const TextSpan(text: ' · '),
                            TextSpan(
                              text: '$occupiedCount occupied',
                              style: const TextStyle(
                                color: AppColors.danger,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'rename') onRename();
                  if (v == 'toggle') onToggle();
                  if (v == 'delete') onDelete();
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'rename', child: Text('Rename')),
                  PopupMenuItem(value: 'toggle', child: Text(hall.active ? 'Mark inactive' : 'Mark active')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
                icon: const Icon(Icons.more_vert, size: 18, color: AppColors.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HallPanel extends StatelessWidget {
  const _HallPanel({
    required this.hall,
    required this.tables,
    required this.occupiedCount,
    required this.freeCount,
    required this.inactiveCount,
    required this.currency,
    required this.orderFor,
    required this.statusLabel,
    required this.elapsed,
    required this.onRenameHall,
    required this.onToggleTable,
    required this.onDeleteTable,
    required this.onMakeFree,
    required this.onViewOrder,
    required this.onNewOrder,
  });

  final Hall? hall;
  final List<DiningTable> tables;
  final int occupiedCount;
  final int freeCount;
  final int inactiveCount;
  final String currency;
  final Order? Function(DiningTable) orderFor;
  final String Function(Order) statusLabel;
  final String Function(Order) elapsed;
  final VoidCallback? onRenameHall;
  final ValueChanged<DiningTable> onToggleTable;
  final ValueChanged<DiningTable> onDeleteTable;
  final ValueChanged<DiningTable> onMakeFree;
  final VoidCallback onViewOrder;
  final VoidCallback onNewOrder;

  @override
  Widget build(BuildContext context) {
    if (hall == null) {
      return const Center(
        child: Text(
          'Select a hall',
          style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${hall!.name} hall',
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              Text(
                '$occupiedCount occupied · $freeCount free · $inactiveCount inactive',
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  color: AppColors.textSubtle,
                ),
              ),
              const SizedBox(width: 8),
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _LegendDot(filled: true, color: AppColors.danger),
                  SizedBox(width: 6),
                  Text('Occupied', style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textMuted)),
                  SizedBox(width: 14),
                  _LegendDot(filled: false, color: AppColors.success),
                  SizedBox(width: 6),
                  Text('Free', style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textMuted)),
                ],
              ),
              OutlinedButton(
                onPressed: onRenameHall,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  side: const BorderSide(color: AppColors.borderStrong),
                  foregroundColor: AppColors.text,
                  backgroundColor: AppColors.surface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text(
                  'Rename hall',
                  style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: tables.isEmpty
                ? const Center(
                    child: Text(
                      'No tables in this hall',
                      style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                    ),
                  )
                : GridView.builder(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 220,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      mainAxisExtent: 160,
                    ),
                    itemCount: tables.length,
                    itemBuilder: (context, i) {
                      final table = tables[i];
                      return _TableCard(
                        table: table,
                        order: orderFor(table),
                        currency: currency,
                        statusLabel: statusLabel,
                        elapsed: elapsed,
                        onToggle: () => onToggleTable(table),
                        onDelete: () => onDeleteTable(table),
                        onMakeFree: () => onMakeFree(table),
                        onViewOrder: onViewOrder,
                        onNewOrder: onNewOrder,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.filled, required this.color});

  final bool filled;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: filled ? color : Colors.transparent,
        borderRadius: BorderRadius.circular(3),
        border: filled ? null : Border.all(color: color, width: 2),
      ),
    );
  }
}

class _TableCard extends StatelessWidget {
  const _TableCard({
    required this.table,
    required this.order,
    required this.currency,
    required this.statusLabel,
    required this.elapsed,
    required this.onToggle,
    required this.onDelete,
    required this.onMakeFree,
    required this.onViewOrder,
    required this.onNewOrder,
  });

  final DiningTable table;
  final Order? order;
  final String currency;
  final String Function(Order) statusLabel;
  final String Function(Order) elapsed;
  final VoidCallback onToggle;
  final VoidCallback onDelete;
  final VoidCallback onMakeFree;
  final VoidCallback onViewOrder;
  final VoidCallback onNewOrder;

  @override
  Widget build(BuildContext context) {
    final inactive = !table.active;
    final occupied = table.active && table.occupied;

    final Color bg;
    final Color border;
    final Color titleColor;
    final double borderWidth;
    if (inactive) {
      bg = AppColors.background;
      border = AppColors.borderStrong;
      titleColor = AppColors.textMuted;
      borderWidth = 1;
    } else if (occupied) {
      bg = AppColors.dangerBg;
      border = AppColors.danger.withValues(alpha: 0.35);
      titleColor = AppColors.dangerText;
      borderWidth = 1;
    } else {
      bg = AppColors.surface;
      border = AppColors.success.withValues(alpha: 0.55);
      titleColor = AppColors.successText;
      borderWidth = 2;
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border, width: borderWidth),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  table.name,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '${table.name} options',
                onSelected: (v) {
                  if (v == 'toggle') onToggle();
                  if (v == 'free') onMakeFree();
                  if (v == 'delete') onDelete();
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'toggle',
                    child: Text(table.active ? 'Mark unavailable' : 'Mark available'),
                  ),
                  if (table.occupied)
                    const PopupMenuItem(value: 'free', child: Text('Make free')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.more_vert, size: 18, color: AppColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (inactive)
            const Text(
              'Inactive · hidden from waiters',
              style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.textMuted),
            )
          else if (occupied) ...[
            Text.rich(
              TextSpan(
                style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.dangerText),
                children: [
                  TextSpan(
                    text: order?.displayId ?? 'Order',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (order != null) TextSpan(text: ' · ${statusLabel(order!)}'),
                ],
              ),
            ),
            if (order != null) ...[
              const SizedBox(height: 2),
              Row(
                children: [
                  MoneyText(
                    order!.totalCents,
                    currency: currency,
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                    color: AppColors.dangerText,
                  ),
                  Text(
                    ' · ${elapsed(order!)}',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      color: AppColors.dangerText,
                    ),
                  ),
                ],
              ),
            ],
          ] else
            const Text(
              'Free',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.successText,
              ),
            ),
          const Spacer(),
          if (inactive)
            _SmallBtn(label: 'Activate', onPressed: onToggle)
          else if (occupied)
            Row(
              children: [
                Flexible(
                  child: _SmallBtn(
                    label: 'View order',
                    onPressed: onViewOrder,
                    bordered: true,
                    dangerTint: true,
                  ),
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: _SmallBtn(
                    label: 'Make free',
                    onPressed: onMakeFree,
                    danger: true,
                  ),
                ),
              ],
            )
          else
            _SmallBtn(label: 'New order here', onPressed: onNewOrder, bordered: true),
        ],
      ),
    );
  }
}

class _SmallBtn extends StatelessWidget {
  const _SmallBtn({
    required this.label,
    required this.onPressed,
    this.bordered = false,
    this.danger = false,
    this.dangerTint = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool bordered;
  final bool danger;
  final bool dangerTint;

  @override
  Widget build(BuildContext context) {
    final labelStyle = const TextStyle(
      fontFamily: 'Inter',
      fontSize: 12,
      fontWeight: FontWeight.w600,
    );
    final labelChild = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      softWrap: false,
      style: labelStyle,
    );

    if (!bordered && danger) {
      return TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 34),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          foregroundColor: AppColors.dangerText,
        ),
        child: labelChild,
      );
    }

    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 34),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        foregroundColor: AppColors.text,
        backgroundColor: AppColors.surface,
        side: BorderSide(
          color: dangerTint ? AppColors.danger.withValues(alpha: 0.35) : AppColors.borderStrong,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      child: labelChild,
    );
  }
}