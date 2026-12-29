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
    String? requireUnusedRecordId,
  });
}

enum WorkoutSyncState {
  local,
  pending,
  confirmed,
  rejected,
  conflict,
  deletionPending,
  deleted,
  deletedQuarantined,
  editPending,
  editConflict;

  bool get conflicting => this == conflict || this == editConflict;
  bool get editingBlocked =>
      conflicting || this == editPending || this == rejected || hidden;

  bool get hidden =>
      this == deletionPending || this == deleted || this == deletedQuarantined;
}

typedef StoredWorkout = ({
  String? payload,
  WorkoutSyncState state,
  String? issue,
});

typedef WorkoutChange = ({StoredWorkout? expected, StoredWorkout next});

abstract class SyncWorkoutStore implements WorkoutStore {
  Future<Map<String, StoredWorkout>> readRecords();

  /// Apply a reconciliation page only if every affected row still matches.
  ///
  /// Import preflight also depends on every existing row, including other
  /// IDs on the same date. When supplied, verify the entire scoped snapshot
  /// inside the same transaction before any write.
  Future<bool> applyRecords(
    Map<String, WorkoutChange> changes, {
    Map<String, StoredWorkout>? expectedSnapshot,
  });

  Future<bool> readAdmission();
  Future<void> writeAdmission(bool admitted);

  @override
  Future<List<String>> readHistory() async => [
    for (final record in (await readRecords()).values)
      // An unreadable conflict is retained for diagnosis, but cannot be
      // decoded as a normal workout or block the rest of history.
      if (!record.state.hidden && record.issue != 'local-invalid')
        ?record.payload,
  ];
}

bool matchesWorkoutSnapshot(
  Map<String, StoredWorkout> current,
  Map<String, StoredWorkout> expected,
) =>
    current.length == expected.length &&
    expected.entries.every((entry) => current[entry.key] == entry.value);

class BlockedWorkoutUpgrade implements Exception {
  const BlockedWorkoutUpgrade();
}

class OutdatedWorkoutStorage implements Exception {
  const OutdatedWorkoutStorage();
}
