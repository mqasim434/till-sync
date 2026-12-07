import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tillsync_ui/tillsync_ui.dart';
import 'package:tillsync_ui/widgets/ui/qty_stepper.dart' as kit;
import 'package:tillsync_ui/widgets/ui/segmented_tabs.dart' as kit_tabs;

/// Dev-only gallery of the TillSync widget kit. Open manually while building UI.
class UiKitPreviewScreen extends StatefulWidget {
  const UiKitPreviewScreen({super.key});

  @override
  State<UiKitPreviewScreen> createState() => _UiKitPreviewScreenState();
}

class _UiKitPreviewScreenState extends State<UiKitPreviewScreen> {
  var _seg = 0;
  var _chip = true;
  var _nav = 'all';
  var _qty = 2;
  var _check = true;
  String? _drop = 'Supplies';
  final _text = TextEditingController(text: 'Sample');

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AppTheme.light(),
      child: Scaffold(
        backgroundColor: TsColors.surface,
        body: Row(
          children: [
            Expanded(
              flex: 5,
              child: TillWallpaper(
                child: Column(
                  children: [
                    TillMenuBar(
                      restaurantName: 'Jugnoo Sajji',
                      screenName: 'Launcher',
                      trailing: [
                        Text('Host online', style: TsText.label.copyWith(color: TsColors.glassText2)),
                        Text('Admin', style: TsText.label.copyWith(color: TsColors.glassText2)),
                        Text(
                          'Sun 30 Nov 10:42',
                          style: TsText.label.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    const SizedBox(height: TsSpace.s24),
                    Text('Good morning', style: TsText.display),
                    const SizedBox(height: TsSpace.s24),
                    Wrap(
                      spacing: TsSpace.s16,
                      runSpacing: TsSpace.s16,
                      children: [
                        AppTile(
                          label: 'Order booth',
                          icon: LucideIcons.store,
                          color: TsModules.orderBooth,
                          iconColor: TsColors.onAccent,
                          onTap: () {},
                        ),
                        AppTile(
                          label: 'Orders',
                          icon: LucideIcons.clipboardList,
                          color: TsModules.orders,
                          onTap: () {},
                        ),
                        AppTile(
                          label: 'Rider',
                          icon: LucideIcons.bike,
                          color: TsModules.rider,
                          addOn: true,
                          onTap: () {},
                        ),
                      ],
                    ),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.only(bottom: TsSize.dockBottom),
                      child: TillDock(
                        items: [
                          TillDockItem(
                            icon: LucideIcons.store,
                            color: TsModules.orderBooth,
                            iconColor: TsColors.onAccent,
                            tooltip: 'Order booth',
                            onTap: () {},
                          ),
                          TillDockItem(
                            icon: LucideIcons.clipboardList,
                            color: TsModules.orders,
                            tooltip: 'Orders',
                            onTap: () {},
                          ),
                        ],
                        onLock: () {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              flex: 6,
              child: ListView(
                padding: const EdgeInsets.all(TsSpace.s24),
                children: [
                  Text('AppWindow', style: TsText.h2),
                  const SizedBox(height: TsSpace.s12),
                  SizedBox(
                    height: 280,
                    child: AppWindow(
                      title: 'Orders',
                      icon: LucideIcons.clipboardList,
                      iconColor: TsModules.orders,
                      onMinimise: () {},
                      onMaximise: () {},
                      onClose: () {},
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SideNav(
                            items: const [
                              SideNavItem(id: 'all', label: 'All orders', count: 12),
                              SideNavItem(id: 'live', label: 'Live', count: 3),
                              SideNavItem(id: 'unpaid', label: 'Unpaid', count: 2),
                            ],
                            selectedId: _nav,
                            onSelect: (id) => setState(() => _nav = id),
                          ),
                          const VerticalDivider(width: 1, color: TsColors.border),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(TsSpace.s16),
                              child: DataTableCard(
                                columns: const [
                                  DataTableColumn(label: 'Order', flex: 2),
                                  DataTableColumn(label: 'Status', flex: 2),
                                  DataTableColumn(label: 'Total', flex: 1, align: TextAlign.right),
                                ],
                                rows: [
                                  DataTableRowData(
                                    selected: true,
                                    cells: const [
                                      DataTableCellData(primary: '#1042', secondary: 'Table 4'),
                                      DataTableCellData(primary: 'Open'),
                                      DataTableCellData(primary: 'Rs 1,240'),
                                    ],
                                    onTap: () {},
                                  ),
                                  const DataTableRowData(
                                    cells: [
                                      DataTableCellData(primary: '#1041', secondary: 'Takeaway'),
                                      DataTableCellData(primary: 'Paid'),
                                      DataTableCellData(primary: 'Rs 860'),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: TsSpace.s24),
                  Text('Controls', style: TsText.h2),
                  const SizedBox(height: TsSpace.s12),
                  Wrap(
                    spacing: TsSpace.s8,
                    runSpacing: TsSpace.s8,
                    children: [
                      TillButton(label: 'Primary', onPressed: () {}),
                      TillButton(label: 'Secondary', variant: TillButtonVariant.secondary, onPressed: () {}),
                      TillButton(label: 'Dark', variant: TillButtonVariant.dark, onPressed: () {}),
                      TillButton(label: 'Danger', variant: TillButtonVariant.danger, onPressed: () {}),
                      TillButton(
                        label: 'With icon',
                        icon: LucideIcons.plus,
                        onPressed: () {},
                      ),
                    ],
                  ),
                  const SizedBox(height: TsSpace.s16),
                  kit_tabs.SegmentedTabs<int>(
                    values: const [0, 1, 2],
                    labels: const ['Today', 'Week', 'Month'],
                    selected: _seg,
                    onChanged: (v) => setState(() => _seg = v),
                  ),
                  const SizedBox(height: TsSpace.s12),
                  Wrap(
                    spacing: TsSpace.s8,
                    children: [
                      TillChip(label: 'Mains', selected: _chip, onTap: () => setState(() => _chip = true)),
                      TillChip(label: 'Drinks', selected: !_chip, onTap: () => setState(() => _chip = false)),
                    ],
                  ),
                  const SizedBox(height: TsSpace.s12),
                  Wrap(
                    spacing: TsSpace.s8,
                    runSpacing: TsSpace.s8,
                    children: const [
                      StatusPill(label: 'Paid', tone: StatusPillTone.green),
                      StatusPill(label: 'Open', tone: StatusPillTone.blue),
                      StatusPill(label: 'Unpaid', tone: StatusPillTone.amber),
                      StatusPill(label: 'Bill printed', tone: StatusPillTone.purple),
                      StatusPill(label: 'Cancelled', tone: StatusPillTone.red),
                      StatusPill(label: 'Unavailable', tone: StatusPillTone.gray),
                    ],
                  ),
                  const SizedBox(height: TsSpace.s16),
                  Row(
                    children: [
                      Expanded(child: KpiCard(label: 'Sales', value: 'Rs 42,800', subline: '+12% vs yesterday', positiveSubline: true)),
                      const SizedBox(width: TsSpace.s12),
                      Expanded(child: KpiCard(label: 'Orders', value: '38', subline: '3 open')),
                    ],
                  ),
                  const SizedBox(height: TsSpace.s16),
                  TillTextField(label: 'Title', controller: _text, hint: 'Expense title'),
                  const SizedBox(height: TsSpace.s12),
                  TillDropdown<String>(
                    label: 'Category',
                    value: _drop,
                    items: const ['Rent', 'Utilities', 'Supplies'],
                    onChanged: (v) => setState(() => _drop = v),
                  ),
                  const SizedBox(height: TsSpace.s12),
                  TillCheckbox(
                    label: 'Track quantity',
                    value: _check,
                    onChanged: (v) => setState(() => _check = v ?? false),
                  ),
                  const SizedBox(height: TsSpace.s12),
                  Row(
                    children: [
                      Text('Qty desktop', style: TsText.label),
                      const SizedBox(width: TsSpace.s12),
                      kit.QtyStepper(value: _qty, onChanged: (v) => setState(() => _qty = v)),
                      const SizedBox(width: TsSpace.s24),
                      Text('Qty tablet', style: TsText.label),
                      const SizedBox(width: TsSpace.s12),
                      kit.QtyStepper(value: _qty, compact: true, onChanged: (v) => setState(() => _qty = v)),
                    ],
                  ),
                  const SizedBox(height: TsSpace.s24),
                  Text('TabletShell', style: TsText.h2),
                  const SizedBox(height: TsSpace.s12),
                  SizedBox(
                    height: 280,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(TsRadius.card),
                      child: TabletShell(
                        title: 'Tables',
                        userName: 'Sara',
                        onHome: () {},
                        child: const Center(child: Text('Tablet content', style: TsText.body)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}