import 'dart:convert';

import '../sync/account_controller.dart';
import 'custom_exercise.dart';
import 'exercise.dart';
import 'storage/workout_store.dart';

String customCatalogStorageKey(
  String? environment,
  String? project,
  String? uid,
) {
  if (uid == null) return 'custom-exercise-v1:local-only';
  if (environment == null || project == null) {
    throw const FormatException('Missing catalog account scope');
  }
  return 'custom-exercise-v1:${accountStorageKey(environment, project, uid)}';
}

class CustomExerciseConflict implements Exception {
  const CustomExerciseConflict();
}

abstract interface class CustomCatalogSource {
  /// Null is an explicitly disabled capability, not a network error.
  Future<List<Exercise>?> readCustomCatalog(String uid, void Function() check);
  Future<Exercise> createCustomExercise(
    String uid,
    Exercise proposed,
    void Function() check,
  );
}

class CustomCatalogStore {
  CustomCatalogStore(this.store, {required this.check});
  final SyncWorkoutStore store;
  final void Function() check;

  Future<List<Exercise>> read() async {
    check();
    final rows = await store.readRecords();
    check();
    return List.unmodifiable([
      for (final entry in rows.entries) _decode(entry.key, entry.value),
    ]);
  }

  Exercise _decode(String key, StoredWorkout row) {
    final payload = row.payload;
    if (row.state != WorkoutSyncState.local ||
        payload == null ||
        row.issue != null) {
      throw const FormatException('Invalid catalog storage record');
    }
    final map = jsonDecode(payload);
    if (map is! Map<String, Object?>) {
      throw const FormatException('Invalid catalog payload');
    }
    return decodeCustomExercise(map, key);
  }

  /// Signed-in callers only remember server-confirmed immutable definitions.
  Future<void> remember(Iterable<Exercise> definitions) async {
    final proposed = <String, Exercise>{};
    for (final definition in definitions) {
      final key = customExerciseKey(definition);
      final previous = proposed[key];
      if (previous != null && previous.id != definition.id) {
        throw const CustomExerciseConflict();
      }
      proposed[key] = definition;
    }
    if (proposed.isEmpty) return;
    if (proposed.length > 1000) {
      throw const FormatException('Catalog too large');
    }
    for (var attempt = 0; attempt < 3; attempt++) {
      check();
      final rows = await store.readRecords();
      check();
      final changes = <String, WorkoutChange>{};
      for (final item in proposed.entries) {
        final old = rows[item.key];
        if (old != null) {
          if (_decode(item.key, old).id != item.value.id) {
            throw const CustomExerciseConflict();
          }
          continue;
        }
        changes[item.key] = (
          expected: null,
          next: (
            payload: jsonEncode(encodeCustomExercise(item.value)),
            state: WorkoutSyncState.local,
            issue: null,
          ),
        );
      }
      if (rows.length + changes.length > 1000) {
        throw const FormatException('Catalog too large');
      }
      check();
      if (changes.isEmpty || await store.applyRecords(changes)) {
        check();
        return;
      }
    }
    throw const StaleWorkout();
  }
}
