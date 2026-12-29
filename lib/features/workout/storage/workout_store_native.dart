import 'package:flutter/services.dart';

import 'workout_store.dart';
import 'workout_store_codec.dart';

SyncWorkoutStore createWorkoutStore([String scope = 'local-only']) =>
    _AndroidWorkoutStore(scope);

class _AndroidWorkoutStore extends SyncWorkoutStore {
  _AndroidWorkoutStore(this._scope);

  static const _channel = MethodChannel('com.matijaburic.gymlog/workouts');
  final String _scope;

  @override
  Future<StoredDraft> readDraft() async {
    final data = (await _channel.invokeMapMethod<String, Object?>('draft', {
      'scope': _scope,
    }))!;
    return (
      revision: data['revision'] as int,
      id: data['id'] as String?,
      payload: data['payload'] as String?,
    );
  }

  @override
  Future<Map<String, StoredWorkout>> readRecords() async {
    final records = (await _channel.invokeMapMethod<String, String>('history', {
      'scope': _scope,
    }))!;
    return records.map((id, row) => MapEntry(id, decodeStoredWorkout(row)));
  }

  @override
  Future<bool> applyRecords(
    Map<String, WorkoutChange> changes, {
    Map<String, StoredWorkout>? expectedSnapshot,
  }) async => (await _channel.invokeMethod<bool>('apply', {
    'scope': _scope,
    if (expectedSnapshot != null)
      'expectedSnapshot': expectedSnapshot.map(
        (id, row) => MapEntry(id, encodeStoredWorkout(row)),
      ),
    'changes': [
      for (final row in changes.entries)
        {
          'id': row.key,
          'expected': row.value.expected == null
              ? null
              : encodeStoredWorkout(row.value.expected!),
          'next': encodeStoredWorkout(row.value.next),
        },
    ],
  }))!;

  @override
  Future<bool> readAdmission() async =>
      (await _channel.invokeMethod<bool>('admission', {'scope': _scope}))!;

  @override
  Future<void> writeAdmission(bool admitted) => _channel.invokeMethod<void>(
    'setAdmission',
    {'scope': _scope, 'admitted': admitted},
  );

  @override
  Future<void> write({
    required StoredDraft expected,
    required String? id,
    required String? draft,
    String? completed,
    String? requireUnusedRecordId,
  }) async {
    final committed = await _channel.invokeMethod<bool>('write', {
      'scope': _scope,
      'revision': expected.revision,
      'expectedId': expected.id,
      'id': id,
      'draft': draft,
      'requireUnusedRecordId': ?requireUnusedRecordId,
      'completed': completed == null
          ? null
          : encodeStoredWorkout((
              payload: completed,
              issue: null,
              state: _scope == 'local-only'
                  ? WorkoutSyncState.local
                  : WorkoutSyncState.pending,
            )),
    });
    if (committed != true) throw const StaleWorkout();
  }
}
