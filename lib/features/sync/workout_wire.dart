import 'dart:convert';

import '../workout/workout_session.dart';

const _sessionFields = {
  'schemaVersion',
  'ownerUid',
  'id',
  'startedAtMs',
  'completedAtMs',
  'isCompleted',
  'exerciseIds',
  'notes',
  'exercises',
};
const _exerciseFields = {'exerciseId', 'exerciseName', 'notes', 'sets'};
const _integerFields = {'durationSeconds', 'averageHeartRateBpm'};
const _decimalFields = {
  'weightKg',
  'assistanceKg',
  'distanceMeters',
  'speedKmh',
  'energyKcal',
};
const _setFields = {
  'id',
  'resistanceMode',
  'resistanceBand',
  'repetitions',
  ..._integerFields,
  ..._decimalFields,
};

const _maxExercises = 50;
const _maxSets = 250;
const _maxNote = 4096;
const _maxLabel = 256;
const _maxDate = 8640000000000000;
const _maxSafeInteger = 9007199254740991;
const integerWorkoutSchema = 1;
const fractionalWorkoutSchema = 2;
const _maxPayloadBytes = 512 * 1024;
final _sessionId = RegExp(r'^[0-9a-f]{32}$');

Map<String, Object?> encodeWorkout(WorkoutSession session, String uid) {
  final hasFraction = session.exercises.any(
    (exercise) =>
        exercise.sets.any((set) => fractionalRepetitions(set.repetitions)),
  );
  final fields = {
    ...session.toMap(),
    'schemaVersion': hasFraction
        ? fractionalWorkoutSchema
        : integerWorkoutSchema,
    'ownerUid': uid,
  };
  decodeWorkout(fields, uid: uid, id: session.id);
  return fields;
}

/// Operates on the domain envelope after the adapter validates and removes
/// the server-managed creation timestamp.
WorkoutSession decodeWorkout(
  Map<String, Object?> fields, {
  required String uid,
  required String id,
}) {
  _requireFields(fields, _sessionFields);
  final version = fields['schemaVersion'];
  final start = fields['startedAtMs'];
  final end = fields['completedAtMs'];
  if (version is! int ||
      (version != integerWorkoutSchema && version != fractionalWorkoutSchema)) {
    throw const FormatException('Unsupported workout schema');
  }
  if (!_sessionId.hasMatch(id) ||
      fields['id'] != id ||
      fields['ownerUid'] != uid ||
      fields['isCompleted'] != true ||
      start is! int ||
      end is! int ||
      start < 0 ||
      end < start ||
      end > _maxDate ||
      !_nullableString(fields['notes'], _maxNote)) {
    throw const FormatException('Invalid workout envelope');
  }
  final entries = fields['exercises'];
  final index = fields['exerciseIds'];
  if (entries is! List<Object?> ||
      index is! List<Object?> ||
      entries.isEmpty ||
      entries.length > _maxExercises ||
      index.length != entries.length) {
    throw const FormatException('Invalid workout exercise list');
  }
  final exerciseIds = <String>{};
  final setIds = <String>{};
  var hasFraction = false;
  for (final (position, value) in entries.indexed) {
    final entry = _requireFields(value, _exerciseFields);
    final exerciseId = entry['exerciseId'];
    final name = entry['exerciseName'];
    final sets = entry['sets'];
    if (exerciseId is! String ||
        exerciseId.isEmpty ||
        exerciseId.length > _maxLabel ||
        index[position] != exerciseId ||
        !exerciseIds.add(exerciseId) ||
        name is! String ||
        name.trim().isEmpty ||
        name.length > _maxLabel ||
        !_nullableString(entry['notes'], _maxNote) ||
        sets is! List<Object?> ||
        sets.isEmpty ||
        sets.length + setIds.length > _maxSets) {
      throw const FormatException('Invalid workout exercise');
    }
    for (final value in sets) {
      final set = _requireFields(value, _setFields);
      final setId = set['id'];
      final mode = set['resistanceMode'];
      final band = set['resistanceBand'];
      if (setId is! String ||
          setId.isEmpty ||
          setId.length > _maxLabel ||
          !setIds.add(setId) ||
          (mode != null && !ResistanceMode.values.any((e) => e.name == mode)) ||
          !_nullableString(band, _maxLabel)) {
        throw const FormatException('Invalid workout set');
      }
      var measured = band is String && band.trim().isNotEmpty;
      final reps = set['repetitions'];
      if (reps != null) {
        if (reps is! num ||
            !validRepetitions(reps) ||
            (version == integerWorkoutSchema && reps is! int)) {
          throw const FormatException('Invalid repetition measurement');
        }
        hasFraction |= fractionalRepetitions(reps);
        measured = true;
      }
      for (final key in _integerFields) {
        final number = set[key];
        if (number == null) continue;
        if (number is! int || number < 0 || number > _maxSafeInteger) {
          throw const FormatException('Invalid integer measurement');
        }
        measured = true;
      }
      for (final key in _decimalFields) {
        final number = set[key];
        if (number == null) continue;
        if (number is! num || !number.isFinite || number < 0) {
          throw const FormatException('Invalid numeric measurement');
        }
        measured = true;
      }
      if (!measured) throw const FormatException('Unmeasured workout set');
    }
  }
  if ((version == fractionalWorkoutSchema) != hasFraction) {
    throw const FormatException('Noncanonical workout schema');
  }
  // JSON includes field names and values. The margin covers Firestore's
  // document path, type/field overhead and the server timestamp.
  if (utf8.encode(jsonEncode(fields)).length > _maxPayloadBytes) {
    throw const FormatException('Workout exceeds sync size limit');
  }
  return WorkoutSession.fromMap(fields);
}

Map<String, Object?> _requireFields(Object? data, Set<String> keys) {
  if (data is! Map<String, Object?> ||
      data.length != keys.length ||
      !keys.every(data.containsKey)) {
    throw const FormatException('Invalid workout fields');
  }
  return data;
}

bool _nullableString(Object? value, int limit) =>
    value == null || (value is String && value.length <= limit);

bool equivalentWorkouts(WorkoutSession a, WorkoutSession b) =>
    _sameValue(a.toMap(), b.toMap());

bool _sameValue(Object? a, Object? b) {
  if (a is List<Object?> && b is List<Object?>) {
    return a.length == b.length &&
        a.indexed.every((entry) => _sameValue(entry.$2, b[entry.$1]));
  }
  if (a is Map<String, Object?> && b is Map<String, Object?>) {
    return a.length == b.length &&
        a.entries.every(
          (entry) =>
              b.containsKey(entry.key) && _sameValue(entry.value, b[entry.key]),
        );
  }
  return a == b;
}
