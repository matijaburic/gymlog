import 'dart:convert';

import 'workout_store.dart';

String encodeStoredWorkout(StoredWorkout record) => jsonEncode({
  'payload': record.payload,
  'state': record.state.name,
  'issue': record.issue,
});

StoredWorkout decodeStoredWorkout(String data) {
  final map = jsonDecode(data) as Map<String, Object?>;
  return (
    payload: map['payload'] as String?,
    state: WorkoutSyncState.values.byName(map['state'] as String),
    issue: map['issue'] as String?,
  );
}
