/// Local calendar day as `YYYY-MM-DD`.
String localDayYmd([DateTime? value]) {
  final d = (value ?? DateTime.now()).toLocal();
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

/// True when [createdAt] falls on local calendar day [ymd].
bool orderCreatedOnLocalDay(String createdAt, String ymd) {
  final created = DateTime.tryParse(createdAt)?.toLocal();
  if (created == null) return false;
  return localDayYmd(created) == ymd;
}

/// Local midnight ISO for [ymd], used until the host business day is known.
String localDayStartIso([String? ymd]) {
  final day = ymd ?? localDayYmd();
  final parts = day.split('-');
  final start = DateTime(
    int.parse(parts[0]),
    int.parse(parts[1]),
    int.parse(parts[2]),
  );
  return start.toUtc().toIso8601String();
}
