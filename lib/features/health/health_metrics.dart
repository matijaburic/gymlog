import '../workout/workout_draft.dart';
import 'health_record.dart';

class HealthMetric {
  const HealthMetric(
    this.key,
    this.label,
    this.unit, {
    this.matchKey,
    this.matchValue,
    this.comparable = true,
  });
  final String key, label, unit;
  final String? matchKey, matchValue;
  final bool comparable;
  num? reading(HealthRecord record) {
    if (matchKey != null && record.text(matchKey!) != matchValue) return null;
    return record.number(key);
  }

  String get title => unit.isEmpty ? label : '$label ($unit)';
}

List<HealthMetric> bodyMetrics(List<HealthRecord> records) => [
  const HealthMetric('weightKg', 'Tjelesna težina', 'kg'),
  const HealthMetric('bodyFatPercent', 'Tjelesna mast', '%'),
  const HealthMetric(
    'muscleMass',
    'Mišićna masa',
    'kg',
    matchKey: 'muscleUnit',
    matchValue: 'kg',
  ),
  const HealthMetric(
    'muscleMass',
    'Mišićna masa',
    '%',
    matchKey: 'muscleUnit',
    matchValue: 'percent',
  ),
  for (final unit in {
    for (final record in records)
      if (record.number('visceralFat') != null) record.text('visceralUnit'),
  })
    HealthMetric(
      'visceralFat',
      'Visceralna mast',
      unit ?? 'nepoznata skala',
      matchKey: 'visceralUnit',
      matchValue: unit,
      comparable: unit != null,
    ),
  const HealthMetric('waistCm', 'Opseg struka', 'cm'),
];

List<HealthMetric> fitnessMetrics(List<HealthRecord> records) => [
  const HealthMetric('maxSpeedKmh', 'Najveća brzina', 'km/h'),
  const HealthMetric('durationSeconds', 'Trajanje testa', 's'),
  for (final source in {
    for (final record in records)
      if (record.number('vo2Max') != null) record.text('vo2Source'),
  })
    HealthMetric(
      'vo2Max',
      'VO₂max · ${vo2SourceLabel(source)}',
      'ml/kg/min',
      matchKey: 'vo2Source',
      matchValue: source,
      comparable: source != null,
    ),
];

/// Do not skip an immediately previous measurement with missing values.
num? healthChange(HealthMetric metric, List<HealthRecord> newestFirst) {
  if (!metric.comparable ||
      newestFirst.length < 2 ||
      newestFirst[0].date == newestFirst[1].date) {
    return null;
  }
  final current = metric.reading(newestFirst[0]);
  final previous = metric.reading(newestFirst[1]);
  if (current == null || previous == null) return null;
  // Calculate using their recorded decimal representations, avoiding binary
  // subtraction artifacts such as 0.10000000000000142 in the UI.
  final a = formatMeasurement(current).split(',');
  final b = formatMeasurement(previous).split(',');
  final aScale = a.length == 2 ? a.last.length : 0;
  final bScale = b.length == 2 ? b.last.length : 0;
  final scale = aScale > bScale ? aScale : bScale;
  final difference =
      BigInt.parse(a.join()) * BigInt.from(10).pow(scale - aScale) -
      BigInt.parse(b.join()) * BigInt.from(10).pow(scale - bScale);
  final magnitude = difference.abs().toString().padLeft(scale + 1, '0');
  final decimal = scale == 0
      ? magnitude
      : '${magnitude.substring(0, magnitude.length - scale)}.${magnitude.substring(magnitude.length - scale)}';
  return num.parse('${difference.isNegative ? '-' : ''}$decimal');
}
