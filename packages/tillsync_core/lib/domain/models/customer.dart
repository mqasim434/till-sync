/// A caller or regular the counter has saved by name.
class Customer {
  const Customer({
    required this.id,
    required this.name,
    required this.phone,
    this.notes,
  });

  final String id;
  final String name;
  final String phone;
  final String? notes;

  factory Customer.fromJson(Map<String, dynamic> json) => Customer(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        phone: json['phone'] as String? ?? '',
        notes: json['notes'] as String?,
      );
}

enum CallOutcome { answered, missed, declined }

/// One finished incoming phone call.
class CallLogEntry {
  const CallLogEntry({
    required this.id,
    required this.outcome,
    required this.startedAt,
    required this.endedAt,
    this.phone,
    this.answeredAt,
    this.customerId,
    this.customerName,
  });

  final String id;

  /// Null when the number is not known, e.g. the caller withheld it.
  final String? phone;
  final CallOutcome outcome;
  final DateTime startedAt;
  final DateTime? answeredAt;
  final DateTime endedAt;
  final String? customerId;
  final String? customerName;

  Duration? get talkTime =>
      answeredAt == null ? null : endedAt.difference(answeredAt!);

  factory CallLogEntry.fromJson(Map<String, dynamic> json) => CallLogEntry(
        id: json['id'] as String,
        phone: json['phone'] as String?,
        outcome: CallOutcome.values.asNameMap()[json['outcome']] ?? CallOutcome.missed,
        startedAt: DateTime.parse(json['started_at'] as String).toLocal(),
        answeredAt: DateTime.tryParse(json['answered_at'] as String? ?? '')?.toLocal(),
        endedAt: DateTime.parse(json['ended_at'] as String).toLocal(),
        customerId: json['customer_id'] as String?,
        customerName: json['customer_name'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'phone': phone,
        'outcome': outcome.name,
        'started_at': startedAt.toUtc().toIso8601String(),
        'answered_at': answeredAt?.toUtc().toIso8601String(),
        'ended_at': endedAt.toUtc().toIso8601String(),
      };
}
