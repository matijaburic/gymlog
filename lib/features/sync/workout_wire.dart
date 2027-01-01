import 'dart:convert';

import '../workout/workout_session.dart';
import '../workout/workout_draft.dart' show hasMeasurement;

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

// Wire v1/v2 preserve their exact original nested fields. New fields are
// permitted only in v3, and only when actually recorded.
const _advancedIntegerFields = {'restSeconds', 'carryKettlebellCount'};
const _advancedDecimalFields = {'cadenceRpm', 'jumpHeightCm', 'boxHeightCm'};
const _advancedSetFields = {
  ..._advancedIntegerFields,
  ..._advancedDecimalFields,
  'carryLaterality',
  'carryPosition',
  'notes',
};

const _maxExercises = 50;
const _maxSets = 250;
const _maxNote = 4096;
const _maxLabel = 256;
const _maxDate = 8640000000000000;
const _maxSafeInteger = 9007199254740991;
const integerWorkoutSchema = 1;
const fractionalWorkoutSchema = 2;
const advancedWorkoutSchema = 3;
const deletedWorkoutSchema = 4;
const editedWorkoutSchema = 5;
const linkedWorkoutSchema = 6;

/// Validate the original local completed-workout envelope without allowing
/// the permissive local decoder to fill missing fields or strip extra fields.
/// A malformed intent must never reserve an ID with a permanent marker.
WorkoutSession decodeDeletionIntent(
  String payload, {
  required String uid,
  required String id,
}) {
  final original = jsonDecode(payload);
  if (original is! Map<String, Object?> ||
      original.containsKey('ownerUid') ||
      original.containsKey('schemaVersion')) {
    throw const FormatException('Invalid local deletion envelope');
  }
  final reconstructed = WorkoutSession.fromMap(original);
  if (uid.isEmpty || !_sameValue(original, reconstructed.toMap())) {
    throw const FormatException('Noncanonical local deletion envelope');
  }
  if (reconstructed.linkedAuthor != null) {
    throw const FormatException('Linked actual is immutable');
  }
  _validateDeletionSession(reconstructed, id);
  _validateEditMetadata(reconstructed);
  return reconstructed;
}

// Validate domain integrity, not current upload size, label/note lengths or
// set-count limits: an older valid local workout can be too large to upload
// yet is still a legitimate deletion intent.
void _validateDeletionSession(WorkoutSession session, String id) {
  if (session.linkedAuthor != null) {
    throw const FormatException('Linked actual is immutable');
  }
  final start = session.startedAt.millisecondsSinceEpoch;
  final end = session.completedAt?.millisecondsSinceEpoch;
  if (!_sessionId.hasMatch(id) ||
      session.id != id ||
      end == null ||
      start < 0 ||
      end < start ||
      end > _maxDate ||
      session.exercises.isEmpty) {
    throw const FormatException('Invalid completed deletion workout');
  }
  final exercises = <String>{};
  final sets = <String>{};
  for (final exercise in session.exercises) {
    if (exercise.exerciseId.trim().isEmpty ||
        !exercises.add(exercise.exerciseId) ||
        exercise.exerciseName.trim().isEmpty ||
        exercise.sets.isEmpty) {
      throw const FormatException('Invalid deletion exercise');
    }
    for (final set in exercise.sets) {
      if (set.id.trim().isEmpty ||
          !sets.add(set.id) ||
          !hasMeasurement(set) ||
          set.toMap().values.whereType<num>().any(
            (v) => !v.isFinite || v < 0,
          ) ||
          (set.repetitions != null && !validRepetitions(set.repetitions!)) ||
          (set.carryKettlebellCount != null &&
              set.carryKettlebellCount != 1 &&
              set.carryKettlebellCount != 2)) {
        throw const FormatException('Invalid deletion set');
      }
    }
  }
}

/// The immutable ID marker replaces all training content. The original
/// completed date preserves deterministic pagination; it is never charted.
Map<String, Object?> encodeDeletedWorkout(WorkoutSession session, String uid) {
  // Even direct callers must supply a complete valid workout, not an ID/date shell.
  _validateDeletionSession(session, session.id);
  _validateEditMetadata(session);
  final fields = <String, Object?>{
    'schemaVersion': deletedWorkoutSchema,
    'ownerUid': uid,
    'id': session.id,
    'completedAtMs': session.completedAt?.millisecondsSinceEpoch,
  };
  if (!validDeletedWorkout(fields, uid: uid, id: session.id)) {
    throw const FormatException('Invalid deletion marker');
  }
  return fields;
}

bool validDeletedWorkout(
  Map<String, Object?> fields, {
  required String uid,
  required String id,
}) {
  final date = fields['completedAtMs'];
  const keys = {'schemaVersion', 'ownerUid', 'id', 'completedAtMs'};
  return fields.keys.toSet().containsAll(keys) &&
      keys.containsAll(fields.keys) &&
      fields['schemaVersion'] is int &&
      fields['schemaVersion'] == deletedWorkoutSchema &&
      fields['ownerUid'] == uid &&
      fields['id'] == id &&
      _sessionId.hasMatch(id) &&
      date is int &&
      date >= 0 &&
      date <= _maxDate;
}

const _maxPayloadBytes = 512 * 1024;
final _sessionId = RegExp(r'^[0-9a-f]{32}$');

Map<String, Object?> encodeWorkout(WorkoutSession session, String uid) {
  if (session.linkedAuthor != null) {
    throw const FormatException('Linked actual requires linked encoder');
  }
  final hasFraction = session.exercises.any(
    (exercise) =>
        exercise.sets.any((set) => fractionalRepetitions(set.repetitions)),
  );
  final hasAdvanced = session.exercises.any(
    (exercise) => exercise.sets.any((set) => set.hasAdvancedMeasurements),
  );
  final fields = {
    ...session.contentMap(),
    'schemaVersion': hasAdvanced
        ? advancedWorkoutSchema
        : hasFraction
        ? fractionalWorkoutSchema
        : integerWorkoutSchema,
    'ownerUid': uid,
  };
  decodeWorkout(fields, uid: uid, id: session.id);
  if (session.editRevision != 0 || session.originalWorkout != null) {
    _validateEditMetadata(session);
    final original = encodeWorkout(session.originalWorkout!, uid);
    final edited = <String, Object?>{
      'schemaVersion': editedWorkoutSchema,
      'ownerUid': uid,
      'id': session.id,
      'completedAtMs': session.completedAt!.millisecondsSinceEpoch,
      'revision': session.editRevision,
      'current': fields,
      'original': original,
    };
    decodeWorkout(edited, uid: uid, id: session.id);
    return edited;
  }
  return fields;
}

/// v6 nests an exact legacy measurement envelope, with immutable actor and
/// assigned-day identity. It is never writable through the legacy encoder.
Map<String, Object?> encodeLinkedWorkout(WorkoutSession session) {
  final a = session.linkedAuthor;
  if (a == null ||
      session.editRevision != 0 ||
      session.originalWorkout != null ||
      session.completedAt == null) {
    throw const FormatException('Invalid linked actual');
  }
  readLinkedWorkoutAuthor(linkedWorkoutAuthorMap(a));
  final actual = encodeWorkout(
    WorkoutSession.fromMap(session.contentMap()),
    a.trainerUid,
  );
  final outer = <String, Object?>{
    'schemaVersion': linkedWorkoutSchema,
    'ownerUid': a.trainerUid,
    'clientId': a.clientId,
    'id': session.id,
    'completedAtMs': session.completedAt!.millisecondsSinceEpoch,
    'recordedByUid': a.clientUid,
    'recordedByRole': 'client',
    'assignmentId': a.assignmentId,
    'dayId': a.dayId,
    'actual': actual,
  };
  decodeLinkedWorkout(
    outer,
    uid: a.trainerUid,
    clientId: a.clientId,
    id: session.id,
  );
  _checkLinkedProofLimits(actual);
  return outer;
}

/// Mirror the conservative Rules proof budget before the local completion
/// becomes immutable. Leave an oversized/unsupported draft editable.
void _checkLinkedProofLimits(Map<String, Object?> actual) {
  int textCost(Object? v, int max) {
    if (v == null) return 0;
    final bytes = utf8.encode(v as String).length;
    if (bytes > max) {
      throw const FormatException('Linked text exceeds proof limit');
    }
    return bytes * 6;
  }

  var cost = 0;
  for (final entry in actual['exercises'] as List<Object?>) {
    final e = entry as Map<String, Object?>;
    cost +=
        256 +
        textCost(e['exerciseId'], 256) +
        textCost(e['exerciseName'], 256) +
        textCost(e['notes'], 4096);
    for (final raw in e['sets'] as List<Object?>) {
      final set = raw as Map<String, Object?>;
      cost +=
          1024 +
          textCost(set['id'], 256) +
          textCost(set['resistanceBand'], 256) +
          textCost(set['notes'], 4096);
      if (set.values.whereType<num>().any((v) => v > _maxSafeInteger)) {
        throw const FormatException('Linked numeric value exceeds proof limit');
      }
    }
  }
  if (cost > 500000 ||
      cost + textCost(actual['notes'], 4096) + 4096 > _maxPayloadBytes) {
    throw const FormatException('Linked result exceeds proof budget');
  }
}

WorkoutSession decodeLinkedWorkout(
  Map<String, Object?> fields, {
  required String uid,
  required String clientId,
  required String id,
}) {
  _requireFields(fields, {
    'schemaVersion',
    'ownerUid',
    'clientId',
    'id',
    'completedAtMs',
    'recordedByUid',
    'recordedByRole',
    'assignmentId',
    'dayId',
    'actual',
  });
  if (fields['schemaVersion'] is! int ||
      fields['schemaVersion'] != linkedWorkoutSchema ||
      fields['ownerUid'] != uid ||
      fields['clientId'] != clientId ||
      fields['id'] != id ||
      fields['recordedByRole'] != 'client' ||
      fields['completedAtMs'] is! int) {
    throw const FormatException('Wrong linked actual scope');
  }
  final author = readLinkedWorkoutAuthor({
    'trainerUid': uid,
    'clientId': clientId,
    'clientUid': fields['recordedByUid'],
    'assignmentId': fields['assignmentId'],
    'dayId': fields['dayId'],
  });
  final nested = fields['actual'];
  if (nested is! Map<String, Object?> ||
      ![
        integerWorkoutSchema,
        fractionalWorkoutSchema,
        advancedWorkoutSchema,
      ].contains(nested['schemaVersion'])) {
    throw const FormatException('Invalid linked measurement envelope');
  }
  // Firestore numeric equality may consider an integral double equal to the
  // validated integer in a proof. Normalize only exact, finite integral
  // values in integer-typed fields, without accepting strings, fractions, or
  // changing any legacy decoder or measurement value.
  Object? exactInt(Object? v) =>
      v is double &&
          v.isFinite &&
          v >= 0 &&
          v <= _maxSafeInteger &&
          v == v.truncate()
      ? v.toInt()
      : v;
  final normalized = <String, Object?>{...nested};
  final rawExercises = nested['exercises'];
  if (rawExercises is List<Object?>) {
    normalized['exercises'] = [
      for (final raw in rawExercises)
        if (raw is Map<String, Object?> && raw['sets'] is List<Object?>)
          <String, Object?>{
            ...raw,
            'sets': [
              for (final set in raw['sets'] as List<Object?>)
                if (set is Map<String, Object?>)
                  <String, Object?>{
                    ...set,
                    for (final field in {
                      ..._integerFields,
                      ..._advancedIntegerFields,
                      if (nested['schemaVersion'] == integerWorkoutSchema)
                        'repetitions',
                    })
                      if (set.containsKey(field)) field: exactInt(set[field]),
                  }
                else
                  set,
            ],
          }
        else
          raw,
    ];
  }
  final actual = decodeWorkout(normalized, uid: uid, id: id);
  if (actual.completedAt?.millisecondsSinceEpoch != fields['completedAtMs'] ||
      utf8.encode(jsonEncode(fields)).length > _maxPayloadBytes) {
    throw const FormatException('Invalid linked actual date or size');
  }
  return WorkoutSession(
    id: id,
    startedAt: actual.startedAt,
    completedAt: actual.completedAt,
    exercises: actual.exercises,
    notes: actual.notes,
    linkedAuthor: author,
  );
}

/// Operates on the domain envelope after the adapter validates and removes
/// the server-managed creation timestamp.
WorkoutSession decodeWorkout(
  Map<String, Object?> fields, {
  required String uid,
  required String id,
}) {
  if (fields['schemaVersion'] == editedWorkoutSchema) {
    return _decodeEditedWorkout(fields, uid: uid, id: id);
  }
  _requireFields(fields, _sessionFields);
  final version = fields['schemaVersion'];
  final start = fields['startedAtMs'];
  final end = fields['completedAtMs'];
  if (version is! int ||
      (version != integerWorkoutSchema &&
          version != fractionalWorkoutSchema &&
          version != advancedWorkoutSchema)) {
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
  var hasAdvanced = false;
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
      final set = _requireSetFields(value, version);
      hasAdvanced |= set.keys.any(_advancedSetFields.contains);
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
      for (final key in _advancedIntegerFields) {
        if (!set.containsKey(key)) continue;
        final number = set[key];
        if (number is! int ||
            number < 0 ||
            number > _maxSafeInteger ||
            (key == 'carryKettlebellCount' && number != 1 && number != 2)) {
          throw const FormatException('Invalid advanced integer measurement');
        }
        if (key == 'restSeconds') measured = true;
      }
      for (final key in _advancedDecimalFields) {
        if (!set.containsKey(key)) continue;
        final number = set[key];
        if (number is! num || !number.isFinite || number < 0) {
          throw const FormatException('Invalid advanced numeric measurement');
        }
        measured = true;
      }
      if (set.containsKey('carryLaterality') &&
          !CarryLaterality.values.any(
            (value) => value.name == set['carryLaterality'],
          )) {
        throw const FormatException('Invalid carry laterality');
      }
      if (set.containsKey('carryPosition') &&
          !CarryPosition.values.any(
            (value) => value.name == set['carryPosition'],
          )) {
        throw const FormatException('Invalid carry position');
      }
      if (set.containsKey('notes')) {
        final notes = set['notes'];
        if (notes is! String ||
            notes.trim().isEmpty ||
            notes.length > _maxNote) {
          throw const FormatException('Invalid set notes');
        }
        measured = true;
      }
      if (!measured) throw const FormatException('Unmeasured workout set');
    }
  }
  if ((version == advancedWorkoutSchema) != hasAdvanced ||
      (version != advancedWorkoutSchema &&
          ((version == fractionalWorkoutSchema) != hasFraction))) {
    throw const FormatException('Noncanonical workout schema');
  }
  // JSON includes field names and values. The margin covers Firestore's
  // document path, type/field overhead and the server timestamp.
  if (utf8.encode(jsonEncode(fields)).length > _maxPayloadBytes) {
    throw const FormatException('Workout exceeds sync size limit');
  }
  return WorkoutSession.fromMap(fields);
}

/// Recognized and strictly validated independently from the new write flag.
/// Both values use legacy v1/v2/v3 measurement envelopes; their combined
/// budget is conservatively limited to the existing 512 KiB ceiling.
WorkoutSession _decodeEditedWorkout(
  Map<String, Object?> fields, {
  required String uid,
  required String id,
}) {
  _requireFields(fields, const {
    'schemaVersion',
    'ownerUid',
    'id',
    'completedAtMs',
    'revision',
    'current',
    'original',
  });
  final revision = fields['revision'];
  final currentFields = fields['current'];
  final originalFields = fields['original'];
  if (fields['schemaVersion'] is! int ||
      fields['ownerUid'] != uid ||
      fields['id'] != id ||
      revision is! int ||
      revision < 1 ||
      revision > maxExactRepetitions ||
      currentFields is! Map<String, Object?> ||
      originalFields is! Map<String, Object?> ||
      !const [1, 2, 3].contains(currentFields['schemaVersion']) ||
      !const [1, 2, 3].contains(originalFields['schemaVersion'])) {
    throw const FormatException('Invalid edited workout envelope');
  }
  final current = decodeWorkout(currentFields, uid: uid, id: id);
  final original = decodeWorkout(originalFields, uid: uid, id: id);
  final session = WorkoutSession(
    id: current.id,
    startedAt: current.startedAt,
    completedAt: current.completedAt,
    exercises: current.exercises,
    notes: current.notes,
    editRevision: revision,
    originalWorkout: original,
  );
  _validateEditMetadata(session);
  if (fields['completedAtMs'] is! int ||
      fields['completedAtMs'] != session.completedAt!.millisecondsSinceEpoch ||
      utf8.encode(jsonEncode(fields)).length > _maxPayloadBytes) {
    throw const FormatException('Invalid edited workout date or size');
  }
  return session;
}

void _validateEditMetadata(WorkoutSession session) {
  final original = session.originalWorkout;
  if (session.editRevision == 0 && original == null) return;
  if (session.editRevision < 1 ||
      session.editRevision > maxExactRepetitions ||
      original == null ||
      original.editRevision != 0 ||
      original.originalWorkout != null ||
      original.id != session.id ||
      original.startedAt != session.startedAt ||
      original.completedAt != session.completedAt) {
    throw const FormatException('Invalid workout revision lineage');
  }
  _validateDeletionSession(original, original.id);
}

/// Strictly validate both the original and selected replacement. The revision
/// cannot change the workout identity, date or immutable source snapshot.
WorkoutSession revisedWorkout(WorkoutSession original, WorkoutSession changes) {
  if (original.linkedAuthor != null ||
      changes.linkedAuthor != null ||
      original.editRevision == maxExactRepetitions ||
      original.id != changes.id ||
      original.startedAt != changes.startedAt ||
      original.completedAt != changes.completedAt) {
    throw const FormatException('Invalid workout revision');
  }
  final revised = WorkoutSession(
    id: original.id,
    startedAt: original.startedAt,
    completedAt: original.completedAt,
    notes: changes.notes,
    exercises: changes.exercises,
    editRevision: original.editRevision + 1,
    originalWorkout: original.originalWorkout ?? original,
  );
  _validateDeletionSession(revised, revised.id);
  _validateEditMetadata(revised);
  return revised;
}

bool sameWorkoutLineage(WorkoutSession a, WorkoutSession b) =>
    equivalentWorkouts(a.originalWorkout ?? a, b.originalWorkout ?? b);

Map<String, Object?> _requireSetFields(Object? data, int version) {
  if (version != advancedWorkoutSchema) return _requireFields(data, _setFields);
  if (data is! Map<String, Object?> ||
      !_setFields.every(data.containsKey) ||
      !data.keys.every(
        (key) => _setFields.contains(key) || _advancedSetFields.contains(key),
      )) {
    throw const FormatException('Invalid advanced workout fields');
  }
  return data;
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
