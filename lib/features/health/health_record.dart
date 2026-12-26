import 'dart:convert';

import '../workout/workout_draft.dart';

enum HealthKind { body, fitness }

enum MuscleUnit { kg, percent }

enum Vo2Source { measured, estimated }

const _base = {'schemaVersion', 'id', 'kind', 'date', 'notes'};
const _body = {
  'weightKg',
  'bodyFatPercent',
  'muscleMass',
  'muscleUnit',
  'visceralFat',
  'visceralUnit',
  'waistCm',
};
const _fitness = {
  'testName',
  'maxSpeedKmh',
  'vo2Max',
  'vo2Unit',
  'vo2Source',
  'durationSeconds',
};
final _idPattern = RegExp(r'^[0-9a-f]{32}$');

String healthDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

DateTime parseHealthDate(String date) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
    throw const FormatException('Invalid measurement date');
  }
  final parsed = DateTime.tryParse(date);
  if (parsed == null || parsed.year < 1 || healthDate(parsed) != date) {
    throw const FormatException('Invalid measurement date');
  }
  return DateTime(parsed.year, parsed.month, parsed.day);
}

/// Separate, date-only health/assessment record. Never encoded as a workout.
/// Every optional measured quantity stays null when absent.
class HealthRecord {
  HealthRecord._(this.fields);
  final Map<String, Object?> fields;
  String get id => fields['id'] as String;
  HealthKind get kind => HealthKind.values.byName(fields['kind'] as String);
  String get date => fields['date'] as String;
  DateTime get localDate => parseHealthDate(date);
  String? get notes => fields['notes'] as String?;
  String? text(String key) => fields[key] as String?;
  num? number(String key) => fields[key] as num?;

  factory HealthRecord.body({
    required String id,
    required String date,
    String? notes,
    num? weightKg,
    num? bodyFatPercent,
    num? muscleMass,
    MuscleUnit? muscleUnit,
    num? visceralFat,
    String? visceralUnit,
    num? waistCm,
  }) => HealthRecord.fromMap({
    'schemaVersion': 1,
    'id': id,
    'kind': 'body',
    'date': date,
    'notes': notes,
    'weightKg': weightKg,
    'bodyFatPercent': bodyFatPercent,
    'muscleMass': muscleMass,
    'muscleUnit': muscleUnit?.name,
    'visceralFat': visceralFat,
    'visceralUnit': visceralUnit,
    'waistCm': waistCm,
  });

  factory HealthRecord.fitness({
    required String id,
    required String date,
    required String testName,
    String? notes,
    num? maxSpeedKmh,
    num? vo2Max,
    Vo2Source? vo2Source,
    int? durationSeconds,
  }) => HealthRecord.fromMap({
    'schemaVersion': 1,
    'id': id,
    'kind': 'fitness',
    'date': date,
    'notes': notes,
    'testName': testName,
    'maxSpeedKmh': maxSpeedKmh,
    'vo2Max': vo2Max,
    'vo2Unit': vo2Max == null ? null : 'ml/kg/min',
    'vo2Source': vo2Source?.name,
    'durationSeconds': durationSeconds,
  });

  factory HealthRecord.fromMap(Map<String, Object?> data) {
    final kind = data['kind'];
    final allowed = switch (kind) {
      'body' => {..._base, ..._body},
      'fitness' => {..._base, ..._fitness},
      _ => throw const FormatException('Invalid health record kind'),
    };
    if (data.length != allowed.length ||
        !allowed.every(data.containsKey) ||
        data['schemaVersion'] != 1 ||
        data['schemaVersion'] is! int ||
        data['id'] is! String ||
        !_idPattern.hasMatch(data['id'] as String) ||
        data['date'] is! String ||
        !_text(data['notes'], 4096)) {
      throw const FormatException('Invalid health record');
    }
    parseHealthDate(data['date'] as String);
    if (kind == 'body') {
      final unit = data['muscleUnit'];
      if (!_number(data['weightKg']) ||
          !_number(data['bodyFatPercent'], max: 100) ||
          !_number(data['muscleMass'], max: unit == 'percent' ? 100 : null) ||
          !_number(data['visceralFat']) ||
          !_number(data['waistCm']) ||
          (data['muscleMass'] == null
              ? unit != null
              : !{'kg', 'percent'}.contains(unit)) ||
          !_text(data['visceralUnit'], 80) ||
          (data['visceralUnit'] != null &&
              (data['visceralFat'] == null ||
                  (data['visceralUnit'] as String).trim().isEmpty))) {
        throw const FormatException('Invalid body measurement');
      }
    } else {
      final source = data['vo2Source'];
      final duration = data['durationSeconds'];
      if (data['testName'] is! String ||
          !_text(data['testName'], 120) ||
          (data['testName'] as String).trim().isEmpty ||
          !_number(data['maxSpeedKmh']) ||
          !_number(data['vo2Max']) ||
          (data['vo2Max'] == null
              ? data['vo2Unit'] != null || source != null
              : data['vo2Unit'] != 'ml/kg/min' ||
                    (source != null &&
                        !{'measured', 'estimated'}.contains(source))) ||
          (duration != null &&
              (duration is! int ||
                  duration < 0 ||
                  duration > 9007199254740991))) {
        throw const FormatException('Invalid fitness measurement');
      }
    }
    return HealthRecord._(
      Map.unmodifiable({for (final key in allowed) key: data[key]}),
    );
  }

  Map<String, Object?> toMap() => Map.of(fields);
  Map<String, Object?> toWire(String uid) => {...fields, 'ownerUid': uid};
  String get payload => jsonEncode(fields);

  static HealthRecord fromPayload(String payload) {
    final decoded = jsonDecode(payload);
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('Invalid health payload');
    }
    return HealthRecord.fromMap(decoded);
  }

  static HealthRecord fromWire(
    Map<String, Object?> wire,
    String uid,
    String id,
  ) {
    final copy = Map<String, Object?>.of(wire);
    if (copy.remove('ownerUid') != uid || copy['id'] != id) {
      throw const FormatException('Wrong health owner');
    }
    return HealthRecord.fromMap(copy);
  }

  bool equivalent(HealthRecord other) =>
      fields.length == other.fields.length &&
      fields.entries.every(
        (e) =>
            other.fields.containsKey(e.key) && other.fields[e.key] == e.value,
      );
}

bool _number(Object? value, {num? max}) =>
    value == null ||
    (value is num &&
        value.isFinite &&
        value >= 0 &&
        value <= (max ?? 9007199254740991));
bool _text(Object? value, int max) =>
    value == null || (value is String && value.length <= max);

String healthValue(num value, String unit) =>
    '${formatMeasurement(value)}${unit.isEmpty ? '' : ' $unit'}';

String vo2SourceLabel(String? value) => switch (value) {
  'measured' => 'Izmjereno',
  'estimated' => 'Procijenjeno',
  _ => 'Način nije zapisan',
};
