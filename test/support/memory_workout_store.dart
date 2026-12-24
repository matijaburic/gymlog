import 'dart:async';
import 'dart:convert';

import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/workout_session.dart';

class MemoryWorkoutStore implements WorkoutStore {
  StoredDraft _draft = (revision: 0, id: null, payload: null);
  final _completed = <String, String>{};
  bool failWrites = false;
  bool failHistory = false;
  Completer<void>? holdWrites;

  void seed(WorkoutSession session) {
    _completed[session.id] = jsonEncode(session.toMap());
  }

  @override
  Future<StoredDraft> readDraft() async => _draft;

  @override
  Future<List<String>> readHistory() async {
    if (failHistory) throw StateError('Synthetic history failure');
    return _completed.values.toList();
  }

  @override
  Future<void> write({
    required StoredDraft expected,
    required String? id,
    required String? draft,
    String? completed,
  }) async {
    await holdWrites?.future;
    if (expected.revision != _draft.revision || expected.id != _draft.id) {
      throw const StaleWorkout();
    }
    if (failWrites) throw StateError('Synthetic write failure');
    if (completed != null) {
      if (_completed.containsKey(expected.id)) throw const StaleWorkout();
      _completed[expected.id!] = completed;
    }
    _draft = (revision: _draft.revision + 1, id: id, payload: draft);
  }
}
