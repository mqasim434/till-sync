import 'models/models.dart';

/// Whether a table can be chosen on the cart (free, or already held by this order).
bool isTableSelectable(
  DiningTable table, {
  String? allowOccupiedTableId,
}) {
  if (!table.active) return false;
  final locked = table.occupied &&
      table.id != allowOccupiedTableId &&
      table.occupiedByOrderId != allowOccupiedTableId;
  return !locked;
}

/// Active free/allowed tables in a hall, sorted like [FloorPlan.tablesForHall].
List<DiningTable> selectableTablesForHall(
  FloorPlan floor,
  String? hallId, {
  String? allowOccupiedTableId,
}) {
  return floor
      .tablesForHall(hallId, activeOnly: true)
      .where((t) => isTableSelectable(t, allowOccupiedTableId: allowOccupiedTableId))
      .toList();
}
