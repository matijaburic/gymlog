import 'package:flutter/services.dart';

import 'workout_store.dart';

WorkoutStore createWorkoutStore() => _AndroidWorkoutStore();

class _AndroidWorkoutStore implements WorkoutStore {
  static const _channel = MethodChannel('com.matijaburic.gymlog/workouts');

  @override
  Future<StoredDraft> readDraft() async {
    final data = (await _channel.invokeMapMethod<String, Object?>('draft'))!;
    return (
      revision: data['revision'] as int,
      id: data['id'] as String?,
      payload: data['payload'] as String?,
    );
  }

  @override
  Future<List<String>> readHistory() async =>
      (await _channel.invokeListMethod<String>('history'))!;

  @override
  Future<void> write({
    required StoredDraft expected,
    required String? id,
    required String? draft,
    String? completed,
  }) async {
    final committed = await _channel.invokeMethod<bool>('write', {
      'revision': expected.revision,
      'expectedId': expected.id,
      'id': id,
      'draft': draft,
      'completed': completed,
    });
    if (committed != true) throw const StaleWorkout();
  }
}
