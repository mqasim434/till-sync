import 'package:flutter_test/flutter_test.dart';
import 'package:tillsync_client/domain/floor_selection.dart';
import 'package:tillsync_client/domain/models/models.dart';

DiningTable table({
  required String id,
  String hallId = 'h1',
  String name = '1',
  bool active = true,
  bool occupied = false,
  String? occupiedByOrderId,
}) {
  return DiningTable(
    id: id,
    hallId: hallId,
    name: name,
    active: active,
    occupied: occupied,
    occupiedByOrderId: occupiedByOrderId,
  );
}

void main() {
  group('isTableSelectable', () {
    test('free active tables are selectable', () {
      expect(isTableSelectable(table(id: 't1')), isTrue);
    });

    test('inactive tables are not selectable', () {
      expect(isTableSelectable(table(id: 't1', active: false)), isFalse);
    });

    test('occupied tables are locked unless allowed for this order', () {
      final occupied = table(
        id: 't1',
        occupied: true,
        occupiedByOrderId: 'ord-1',
      );
      expect(isTableSelectable(occupied), isFalse);
      expect(
        isTableSelectable(occupied, allowOccupiedTableId: 'ord-1'),
        isTrue,
      );
      expect(
        isTableSelectable(occupied, allowOccupiedTableId: 't1'),
        isTrue,
      );
      expect(
        isTableSelectable(occupied, allowOccupiedTableId: 'other'),
        isFalse,
      );
    });
  });

  group('FloorPlan.tablesForHall + selectableTablesForHall', () {
    final floor = FloorPlan(
      halls: const [
        Hall(id: 'h1', name: 'Garden'),
        Hall(id: 'h2', name: 'Roof'),
      ],
      tables: [
        table(id: 'a', hallId: 'h1', name: '1'),
        table(id: 'b', hallId: 'h1', name: '2', occupied: true, occupiedByOrderId: 'o1'),
        table(id: 'c', hallId: 'h1', name: '3', active: false),
        table(id: 'd', hallId: 'h2', name: '1'),
      ],
    );

    test('tablesForHall filters by hall and activeOnly', () {
      expect(floor.tablesForHall('h1').map((t) => t.id), ['a', 'b']);
      expect(floor.tablesForHall('h1', activeOnly: false).map((t) => t.id), ['a', 'b', 'c']);
    });

    test('selectableTablesForHall hides occupied unless allowed', () {
      expect(
        selectableTablesForHall(floor, 'h1').map((t) => t.id),
        ['a'],
      );
      expect(
        selectableTablesForHall(floor, 'h1', allowOccupiedTableId: 'o1').map((t) => t.id),
        ['a', 'b'],
      );
    });

    test('DiningTable.label includes hall when present', () {
      final t = DiningTable(
        id: 't',
        hallId: 'h1',
        name: '12',
        hallName: 'Garden',
      );
      expect(t.label, 'Garden · 12');
    });

    test('FloorPlan.fromJson maps occupied flags', () {
      final parsed = FloorPlan.fromJson({
        'halls': [
          {'id': 'h1', 'name': 'Main', 'sort_order': 0, 'active': 1},
        ],
        'tables': [
          {
            'id': 't1',
            'hall_id': 'h1',
            'name': '1',
            'hall_name': 'Main',
            'sort_order': 0,
            'active': 1,
            'occupied': true,
            'occupied_by_order_id': 'ord-9',
          },
        ],
      });
      expect(parsed.tables.single.occupied, isTrue);
      expect(parsed.tables.single.occupiedByOrderId, 'ord-9');
      expect(parsed.halls.single.name, 'Main');
    });
  });
}
