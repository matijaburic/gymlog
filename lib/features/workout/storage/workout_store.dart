typedef StoredDraft = ({int revision, String? id, String? payload});

class StaleWorkout implements Exception {
  const StaleWorkout();
}

class InvalidWorkout implements Exception {
  const InvalidWorkout();
}

abstract interface class WorkoutStore {
  Future<StoredDraft> readDraft();
  Future<List<String>> readHistory();

  /// Compare and replace the active draft, optionally inserting a completed
  /// session under the old draft ID, in the same committed transaction.
  Future<void> write({
    required StoredDraft expected,
    required String? id,
    required String? draft,
    String? completed,
  });
}

enum WorkoutSyncState { local, pending, confirmed, rejected, conflict }

typedef StoredWorkout = ({
  String? payload,
  WorkoutSyncState state,
  String? issue,
});

typedef WorkoutChange = ({StoredWorkout? expected, StoredWorkout next});

abstract class SyncWorkoutStore implements WorkoutStore {
  Future<Map<String, StoredWorkout>> readRecords();

  /// Apply a reconciliation page only if every affected row still matches.
  Future<bool> applyRecords(Map<String, WorkoutChange> changes);

  Future<bool> readAdmission();
  Future<void> writeAdmission(bool admitted);

  @override
  Future<List<String>> readHistory() async => [
    for (final record in (await readRecords()).values)
      if (record.payload case final payload?) payload,
  ];
}

class BlockedWorkoutUpgrade implements Exception {
  const BlockedWorkoutUpgrade();
}

class OutdatedWorkoutStorage implements Exception {
  const OutdatedWorkoutStorage();
}
