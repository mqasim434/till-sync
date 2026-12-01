import 'package:flutter/material.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';
import 'till_card.dart';

class DataTableColumn {
  const DataTableColumn({
    required this.label,
    this.flex = 1,
    this.align = TextAlign.left,
  });

  final String label;
  final int flex;
  final TextAlign align;
}

class DataTableRowData {
  const DataTableRowData({
    required this.cells,
    this.id,
    this.selected = false,
    this.onTap,
  });

  final List<DataTableCellData> cells;
  final String? id;
  final bool selected;
  final VoidCallback? onTap;
}

class DataTableCellData {
  const DataTableCellData({required this.primary, this.secondary});

  final String primary;
  final String? secondary;
}

class DataTableCard extends StatelessWidget {
  const DataTableCard({
    super.key,
    required this.columns,
    required this.rows,
    this.emptyMessage = 'No rows',
  });

  final List<DataTableColumn> columns;
  final List<DataTableRowData> rows;
  final String emptyMessage;

  Widget get _header => Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TsSize.tableCellPadH,
          vertical: TsSize.tableCellPadV,
        ),
        child: Row(
          children: [
            for (final col in columns)
              Expanded(
                flex: col.flex,
                child: Text(
                  col.label.toUpperCase(),
                  textAlign: col.align,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TsText.tableHeader,
                ),
              ),
          ],
        ),
      );

  Widget _body({required bool fill}) {
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(TsSpace.s24),
        child: Text(emptyMessage, style: TsText.caption, textAlign: TextAlign.center),
      );
    }
    return ListView.separated(
      shrinkWrap: !fill,
      physics: fill ? const ClampingScrollPhysics() : const NeverScrollableScrollPhysics(),
      itemCount: rows.length,
      separatorBuilder: (_, __) => const Divider(height: 1, color: TsColors.divider),
      itemBuilder: (context, i) => _Row(columns: columns, data: rows[i]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return TillCard(
      padding: EdgeInsets.zero,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bounded = constraints.hasBoundedHeight && constraints.maxHeight.isFinite;
          if (bounded) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header,
                const Divider(height: 1, color: TsColors.divider),
                Expanded(child: _body(fill: true)),
              ],
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header,
              const Divider(height: 1, color: TsColors.divider),
              _body(fill: false),
            ],
          );
        },
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.columns, required this.data});

  final List<DataTableColumn> columns;
  final DataTableRowData data;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      color: data.selected ? TsColors.selectedRow : Colors.transparent,
      padding: const EdgeInsets.symmetric(
        horizontal: TsSize.tableCellPadH,
        vertical: TsSize.tableCellPadV,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < columns.length; i++)
            Expanded(
              flex: columns[i].flex,
              child: i < data.cells.length
                  ? _Cell(data: data.cells[i], align: columns[i].align)
                  : const SizedBox.shrink(),
            ),
        ],
      ),
    );
    if (data.onTap == null) return content;
    return InkWell(onTap: data.onTap, child: content);
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.data, required this.align});

  final DataTableCellData data;
  final TextAlign align;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: align == TextAlign.right
          ? CrossAxisAlignment.end
          : align == TextAlign.center
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
      children: [
        Text(
          data.primary,
          textAlign: align,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          softWrap: false,
          style: TsText.body,
        ),
        if (data.secondary != null && data.secondary!.isNotEmpty)
          Text(
            data.secondary!,
            textAlign: align,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            softWrap: false,
            style: TsText.caption,
          ),
      ],
    );
  }
}