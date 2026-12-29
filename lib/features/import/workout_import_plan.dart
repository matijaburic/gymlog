import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../sync/workout_wire.dart';
import '../workout/storage/workout_store.dart';
import '../workout/workout_session.dart';
import '../workout/workout_repository.dart';
import 'workout_notes.dart';

/// Immutable, fully validated candidate. The same canonical content and civil
/// date always use the same ID, independently of pasted spelling or retries.
class WorkoutImportPlan {
  WorkoutImportPlan._(Iterable<WorkoutSession> sessions)
    : sessions = List.unmodifiable(sessions);

  final List<WorkoutSession> sessions;

  factory WorkoutImportPlan.fromRows(Iterable<ImportRow> input) {
    final rows = input.toList(growable: false);
    if (rows.isEmpty || rows.any((row) => !row.ready)) {
      throw const FormatException('Unresolved import rows');
    }
    final grouped = <String, List<ImportRow>>{};
    for (final row in rows) {
      grouped.putIfAbsent(_civilDate(row.date!), () => []).add(row);
    }
    // A single atomic local transaction is bounded. The UI can split a
    // longer source into explicit independently confirmed batches.
    if (grouped.length > 100) {
      throw const FormatException('Too many workouts in one import');
    }
    final sessions = <WorkoutSession>[];
    for (final day in grouped.entries) {
      final date = day.value.first.date!;
      final exercises = <String, List<ImportRow>>{};
      for (final row in day.value) {
        exercises.putIfAbsent(row.exercise!.id, () => []).add(row);
      }
      var setIndex = 0;
      final results = <WorkoutExercise>[];
      for (final group in exercises.values) {
        final first = group.first;
        final exercise = first.exercise!;
        if (group.any(
          (row) =>
              row.exercise!.name != exercise.name ||
              row.exercise!.measurementProfile != exercise.measurementProfile,
        )) {
          throw const FormatException('Conflicting exercise definitions');
        }
        final sets = <WorkoutSet>[
          for (final row in group)
            for (final set in row.sets)
              WorkoutSet.fromMap({...set.toMap(), 'id': 'set-${++setIndex}'}),
        ];
        results.add(
          WorkoutExercise(
            exerciseId: exercise.id,
            exerciseName: exercise.name,
            sets: sets,
            // Retain original source, not a fabricated measurement.
            notes: group.map((row) => 'Izvor: ${row.source}').join('\n'),
          ),
        );
      }
      final session = WorkoutSession(
        id: _fingerprint(date, results).substring(0, 32),
        startedAt: date,
        completedAt: date,
        exercises: results,
      );
      // Use the existing strict wire validator even for local-only import.
      encodeWorkout(session, 'local');
      sessions.add(session);
    }
    return WorkoutImportPlan._(sessions);
  }
}

String _civilDate(DateTime date) {
  final local = date.toLocal();
  return '${local.year}-${local.month}-${local.day}';
}

String _fingerprint(DateTime date, Iterable<WorkoutExercise> exercises) {
  final ordered = exercises.toList()
    ..sort((a, b) => a.exerciseId.compareTo(b.exerciseId));
  return sha256
      .convert(
        utf8.encode(
          jsonEncode([
            'gymlog-import-v2',
            _civilDate(date),
            for (final exercise in ordered)
              [
                exercise.exerciseId,
                for (final set in exercise.sets) _fingerprintSet(set),
              ],
          ]),
        ),
      )
      .toString();
}

// Numeric JSON rendering differs between Dart VM and JS. Encode each numeric
// measurement as the same IEEE-754 binary64 bytes, using hex strings rather
// than 64-bit integer conversions (which would lose bits on JS).
Map<String, Object?> _fingerprintSet(WorkoutSet set) => {
  for (final entry in set.toMap().entries)
    if (entry.key != 'id')
      entry.key: entry.value is num
          ? _fingerprintNumber(entry.value as num)
          : entry.value,
};

List<String> _fingerprintNumber(num value) {
  final bytes = ByteData(8)
    ..setFloat64(0, value == 0 ? 0.0 : value.toDouble(), Endian.big);
  return [
    'f64',
    List.generate(
      8,
      (i) => bytes.getUint8(i).toRadixString(16).padLeft(2, '0'),
    ).join(),
  ];
}

enum ImportConflict { existingDate, deletedOrConflicted }

class WorkoutImportConflict implements Exception {
  const WorkoutImportConflict(this.conflicts);
  final Map<String, ImportConflict> conflicts;
}

/// The captured store must belong to the same personal/coaching activation
/// that displayed the preview. Check after reading and before committing.
/// A retry never overwrites a workout, including tombstones.
typedef _PreparedImport = ({
  Map<String, StoredWorkout> snapshot,
  Map<String, WorkoutChange> changes,
});

Future<_PreparedImport> _prepareWorkoutImport(
  SyncWorkoutStore store,
  WorkoutImportPlan plan, {
  required bool sync,
  required void Function() check,
}) async {
  check();
  final records = await store.readRecords();
  check();
  final changes = <String, WorkoutChange>{};
  final conflicts = <String, ImportConflict>{};
  final occupied = <String>{};
  for (final record in records.values) {
    if (record.state.hidden) continue;
    if (record.payload == null ||
        record.state.conflicting ||
        record.state == WorkoutSyncState.editPending ||
        record.state == WorkoutSyncState.rejected) {
      throw const StaleWorkout();
    }
    // If existing records cannot be decoded, require recovery before import.
    final existing = decodeLocalWorkout(record.payload!);
    occupied.add(_civilDate(existing.completedAt!));
  }
  for (final session in plan.sessions) {
    final existing = records[session.id];
    final day = _civilDate(session.completedAt!);
    if (existing != null) {
      if (!existing.state.hidden &&
          !existing.state.conflicting &&
          existing.state != WorkoutSyncState.editPending &&
          existing.state != WorkoutSyncState.rejected &&
          existing.payload != null) {
        try {
          final current = decodeLocalWorkout(existing.payload!);
          if (_fingerprint(current.completedAt!, current.exercises) ==
              _fingerprint(session.completedAt!, session.exercises)) {
            // Identical committed import: idempotent retry, no write.
            continue;
          }
        } catch (_) {
          // Corrupt or conflicting data must not be overwritten.
        }
      }
      conflicts[day] = ImportConflict.deletedOrConflicted;
    } else if (occupied.contains(day)) {
      conflicts[day] = ImportConflict.existingDate;
    } else {
      changes[session.id] = (
        expected: null,
        next: (
          payload: jsonEncode(session.toMap()),
          state: sync ? WorkoutSyncState.pending : WorkoutSyncState.local,
          issue: null,
        ),
      );
    }
  }
  if (conflicts.isNotEmpty) {
    throw WorkoutImportConflict(Map.unmodifiable(conflicts));
  }
  check();
  return (
    snapshot: Map<String, StoredWorkout>.unmodifiable(records),
    changes: changes,
  );
}

Future<void> validateWorkoutImport(
  SyncWorkoutStore store,
  WorkoutImportPlan plan, {
  required void Function() check,
}) async {
  await _prepareWorkoutImport(store, plan, sync: false, check: check);
}

Future<int> persistWorkoutImport(
  SyncWorkoutStore store,
  WorkoutImportPlan plan, {
  required bool sync,
  required void Function() check,
}) async {
  final prepared = await _prepareWorkoutImport(
    store,
    plan,
    sync: sync,
    check: check,
  );
  check();
  if (!await store.applyRecords(
    prepared.changes,
    expectedSnapshot: prepared.snapshot,
  )) {
    throw const StaleWorkout();
  }
  // Returning after a scope switch must not invalidate or display the new
  // account's data; the old store's completed atomic batch remains durable.
  return prepared.changes.length;
}
