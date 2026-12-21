class BusinessDay {
  const BusinessDay({
    required this.id,
    required this.dayKey,
    required this.startedAt,
    this.endedAt,
  });

  final String id;
  final String dayKey;
  final String startedAt;
  final String? endedAt;

  factory BusinessDay.fromJson(Map<String, dynamic> json) {
    return BusinessDay(
      id: json['id']?.toString() ?? '',
      dayKey: json['day_key']?.toString() ?? '',
      startedAt: json['started_at']?.toString() ?? '',
      endedAt: () {
        final raw = json['ended_at']?.toString();
        if (raw == null || raw.isEmpty) return null;
        return raw;
      }(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'day_key': dayKey,
        'started_at': startedAt,
        'ended_at': endedAt,
      };
}

class BusinessDayState {
  const BusinessDayState({
    required this.current,
    this.previous,
  });

  final BusinessDay current;
  final BusinessDay? previous;

  factory BusinessDayState.fromJson(Map<String, dynamic> json) {
    final currentJson = json['current'];
    final previousJson = json['previous'];
    return BusinessDayState(
      current: currentJson is Map
          ? BusinessDay.fromJson(Map<String, dynamic>.from(currentJson))
          : BusinessDay(
              id: '',
              dayKey: json['day_key']?.toString() ?? '',
              startedAt: json['started_at']?.toString() ?? '',
            ),
      previous: previousJson is Map
          ? BusinessDay.fromJson(Map<String, dynamic>.from(previousJson))
          : null,
    );
  }
}

/// True when [createdAt] belongs to the open shift window.
bool orderInBusinessWindow(
  String createdAt, {
  required String? startedAt,
  String? endedAt,
}) {
  final created = DateTime.tryParse(createdAt);
  if (created == null) return false;
  if (startedAt == null || startedAt.isEmpty) return false;
  final start = DateTime.tryParse(startedAt);
  if (start == null) return false;
  if (created.isBefore(start)) return false;
  if (endedAt != null && endedAt.isNotEmpty) {
    final end = DateTime.tryParse(endedAt);
    // Closed days store ended_at as the last order timestamp, so that order stays in the window.
    if (end != null && created.isAfter(end)) return false;
  }
  return true;
}
