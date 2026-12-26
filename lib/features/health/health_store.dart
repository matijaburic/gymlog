import '../sync/account_controller.dart';
import '../workout/storage/workout_store.dart';
import 'health_record.dart';

/// Uses the mature transactional local row store in a disjoint namespace.
/// Existing workout scopes are either 'local-only' or JSON arrays. Health
/// scopes cannot collide with them and are never read by workout repositories.
String healthStorageKey(String? environment, String? project, String? uid) {
  if (uid == null) return 'health-v1:local-only';
  if (environment == null || project == null) {
    throw const FormatException('Missing health scope');
  }
  return 'health-v1:${accountStorageKey(environment, project, uid)}';
}

class HealthSnapshot {
  HealthSnapshot(this.records, this.pending, this.conflicts, this.invalid);
  final List<HealthRecord> records;
  final int pending;
  final int conflicts;
  final int invalid;
}

class HealthStore {
  HealthStore(this.store, {required this.signedIn, required this.check});
  final SyncWorkoutStore store;
  final bool signedIn;
  final void Function() check;

  Future<HealthSnapshot> read() async {
    check();
    final rows = await store.readRecords();
    check();
    final records = <HealthRecord>[];
    var pending = 0, conflicts = 0, invalid = 0;
    for (final entry in rows.entries) {
      final row = entry.value;
      if (row.state == WorkoutSyncState.pending) pending++;
      if (row.state == WorkoutSyncState.conflict) {
        conflicts++;
        continue;
      }
      if (row.payload == null) {
        invalid++;
        continue;
      }
      try {
        final record = HealthRecord.fromPayload(row.payload!);
        if (record.id != entry.key) {
          throw const FormatException('Wrong health identifier');
        }
        records.add(record);
      } on FormatException {
        invalid++;
      }
    }
    records.sort((a, b) {
      final date = b.date.compareTo(a.date);
      return date == 0 ? b.id.compareTo(a.id) : date;
    });
    return HealthSnapshot(
      List.unmodifiable(records),
      pending,
      conflicts,
      invalid,
    );
  }

  Future<void> save(HealthRecord record) async {
    check();
    final committed = await store.applyRecords({
      record.id: (
        expected: null,
        next: (
          payload: record.payload,
          state: signedIn ? WorkoutSyncState.pending : WorkoutSyncState.local,
          issue: null,
        ),
      ),
    });
    check();
    if (!committed) {
      final existing = (await store.readRecords())[record.id];
      check();
      if (existing?.payload == null ||
          existing!.state == WorkoutSyncState.conflict ||
          !HealthRecord.fromPayload(existing.payload!).equivalent(record)) {
        throw const StaleWorkout();
      }
    }
  }
}
