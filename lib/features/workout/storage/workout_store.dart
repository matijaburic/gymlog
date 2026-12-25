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
