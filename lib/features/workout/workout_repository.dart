import 'dart:convert';
import 'dart:math';

import 'exercise.dart';
import 'storage/workout_store.dart';
import 'storage/workout_store_native.dart'
    if (dart.library.js_interop) 'storage/workout_store_web.dart';
import 'workout_draft.dart';
import 'workout_session.dart';

typedef DraftSnapshot = ({int revision, WorkoutDraft? draft});

abstract interface class WorkoutRepository {
  Future<DraftSnapshot> loadDraft();
  Future<List<WorkoutSession>> loadHistory();
  Future<DraftSnapshot> start(DraftSnapshot expected);
  Future<DraftSnapshot> save(DraftSnapshot expected, WorkoutDraft draft);
  Future<DraftSnapshot> finish(DraftSnapshot expected);
  Future<List<WorkoutExercise>> prefill(List<Exercise> exercises);
}

class LocalWorkoutRepository implements WorkoutRepository {
  LocalWorkoutRepository({WorkoutStore? store, DateTime Function()? clock})
    : _store = store ?? createWorkoutStore(),
      _clock = clock ?? DateTime.now;

  final WorkoutStore _store;
  final DateTime Function() _clock;

  @override
  Future<DraftSnapshot> loadDraft() async => _decode(await _store.readDraft());

  DraftSnapshot _decode(StoredDraft data) {
    final payload = data.payload;
    final draft = payload == null
        ? null
        : WorkoutDraft.fromMap(jsonDecode(payload) as Map<String, Object?>);
    if (draft?.session.id != data.id || draft?.session.completedAt != null) {
      throw const FormatException('Invalid active workout');
    }
    return (revision: data.revision, draft: draft);
  }

  @override
  Future<List<WorkoutSession>> loadHistory() async {
    final sessions = (await _store.readHistory())
        .map(
          (record) => WorkoutSession.fromMap(
            jsonDecode(record) as Map<String, Object?>,
          ),
        )
        .toList();
    if (sessions.any((session) => session.completedAt == null)) {
      throw const FormatException('Invalid completed workout');
    }
    return sessions..sort((a, b) {
      final time = b.completedAt!.compareTo(a.completedAt!);
      return time != 0 ? time : b.id.compareTo(a.id);
    });
  }

  @override
  Future<DraftSnapshot> start(DraftSnapshot expected) {
    if (expected.draft != null) throw const StaleWorkout();
    return _write(
      expected,
      WorkoutDraft(WorkoutSession(id: newWorkoutId(), startedAt: _now())),
    );
  }

  @override
  Future<DraftSnapshot> save(DraftSnapshot expected, WorkoutDraft draft) {
    if (expected.draft?.session.id != draft.session.id) {
      throw const StaleWorkout();
    }
    return _write(expected, draft);
  }

  @override
  Future<DraftSnapshot> finish(DraftSnapshot expected) async {
    final current = await loadDraft();
    if (current.revision != expected.revision ||
        current.draft?.session.id != expected.draft?.session.id) {
      throw const StaleWorkout();
    }
    final draft = current.draft;
    if (draft == null || !draft.canFinish) throw const InvalidWorkout();
    final session = draft.session;
    return _write(
      current,
      null,
      completed: WorkoutSession(
        id: session.id,
        startedAt: session.startedAt,
        completedAt: _now(),
        notes: session.notes,
        exercises: session.exercises,
      ),
    );
  }

  Future<DraftSnapshot> _write(
    DraftSnapshot expected,
    WorkoutDraft? draft, {
    WorkoutSession? completed,
  }) async {
    await _store.write(
      expected: (
        revision: expected.revision,
        id: expected.draft?.session.id,
        payload: null,
      ),
      id: draft?.session.id,
      draft: draft == null ? null : jsonEncode(draft.toMap()),
      completed: completed == null ? null : jsonEncode(completed.toMap()),
    );
    return (revision: expected.revision + 1, draft: draft);
  }

  DateTime _now() => DateTime.fromMillisecondsSinceEpoch(
    _clock().millisecondsSinceEpoch,
    isUtc: true,
  );

  @override
  Future<List<WorkoutExercise>> prefill(List<Exercise> exercises) async {
    if (exercises.isEmpty) return const [];
    final history = await loadHistory();
    return [
      for (final exercise in exercises)
        WorkoutExercise(
          exerciseId: exercise.id,
          exerciseName: exercise.name,
          sets: _prefilledSets(exercise.id, history),
        ),
    ];
  }

  List<WorkoutSet> _prefilledSets(String id, List<WorkoutSession> history) {
    for (final session in history) {
      final entries = session.exercises.where(
        (entry) => entry.exerciseId == id,
      );
      if (entries.isEmpty) continue;
      final sets = entries.expand((entry) => entry.sets).toList();
      if (sets.isEmpty) break;
      return [
        for (final set in sets)
          WorkoutSet.fromMap({...set.toMap(), 'id': newWorkoutId()}),
      ];
    }
    return [WorkoutSet(id: newWorkoutId())];
  }
}

final _random = Random.secure();

String newWorkoutId() => List.generate(
  16,
  (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();
