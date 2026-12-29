import 'dart:convert';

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
            'gymlog-import-v1',
            _civilDate(date),
            for (final exercise in ordered)
              [
                exercise.exerciseId,
                for (final set in exercise.sets) set.toMap()..remove('id'),
              ],
          ]),
        ),
      )
      .toString();
}

enum ImportConflict { existingDate, deletedOrConflicted }

class WorkoutImportConflict implements Exception {
  const WorkoutImportConflict(this.conflicts);
  final Map<String, ImportConflict> conflicts;
}

/// The captured store must belong to the same personal/coaching activation
/// that displayed the preview. Check after reading and before committing.
/// A retry never overwrites a workout, including tombstones.
Future<Map<String, WorkoutChange>> _prepareWorkoutImport(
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
  return changes;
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
  final changes = await _prepareWorkoutImport(
    store,
    plan,
    sync: sync,
    check: check,
  );
  check();
  if (changes.isEmpty) return 0;
  if (!await store.applyRecords(changes)) throw const StaleWorkout();
  // Returning after a scope switch must not invalidate or display the new
  // account's data; the old store's completed atomic batch remains durable.
  return changes.length;
}
