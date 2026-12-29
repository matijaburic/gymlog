import 'dart:async';
import 'dart:convert';

import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/workout_session.dart';

class MemoryWorkoutStore extends SyncWorkoutStore {
  StoredDraft _draft = (revision: 0, id: null, payload: null);
  final _completed = <String, StoredWorkout>{};
  WorkoutSyncState completionState = WorkoutSyncState.local;
  bool failAcknowledgment = false;
  bool admitted = false;
  bool failWrites = false;
  bool failHistory = false;
  Completer<void>? holdWrites;

  void seed(WorkoutSession session) {
    _completed[session.id] = (
      payload: jsonEncode(session.toMap()),
      state: completionState,
      issue: null,
    );
  }

  @override
  Future<StoredDraft> readDraft() async => _draft;

  @override
  Future<Map<String, StoredWorkout>> readRecords() async {
    if (failHistory) throw StateError('Synthetic history failure');
    return Map.of(_completed);
  }

  @override
  Future<bool> applyRecords(
    Map<String, WorkoutChange> changes, {
    Map<String, StoredWorkout>? expectedSnapshot,
  }) async {
    if (failAcknowledgment) {
      throw StateError('Synthetic acknowledgment failure');
    }
    if (expectedSnapshot != null &&
        !matchesWorkoutSnapshot(_completed, expectedSnapshot)) {
      return false;
    }
    for (final change in changes.entries) {
      if (_completed[change.key] != change.value.expected) return false;
    }
    _completed.addAll(changes.map((id, change) => MapEntry(id, change.next)));
    return true;
  }

  @override
  Future<bool> readAdmission() async => admitted;

  @override
  Future<void> writeAdmission(bool admitted) async {
    this.admitted = admitted;
  }

  @override
  Future<void> write({
    required StoredDraft expected,
    required String? id,
    required String? draft,
    String? completed,
    String? requireUnusedRecordId,
  }) async {
    await holdWrites?.future;
    if (expected.revision != _draft.revision || expected.id != _draft.id) {
      throw const StaleWorkout();
    }
    if (failWrites) throw StateError('Synthetic write failure');
    if (requireUnusedRecordId != null &&
        _completed.containsKey(requireUnusedRecordId)) {
      throw const StaleWorkout();
    }
    if (completed != null) {
      if (_completed.containsKey(expected.id)) throw const StaleWorkout();
      _completed[expected.id!] = (
        payload: completed,
        state: completionState,
        issue: null,
      );
    }
    _draft = (revision: _draft.revision + 1, id: id, payload: draft);
  }
}
