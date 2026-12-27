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
  Future<List<WorkoutSession>> loadReferenceHistory();
  Future<int> pendingDeletions();
  Future<void> deleteCompleted(
    WorkoutSession session, {
    required bool sync,
    required void Function() check,
  });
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
  Future<List<WorkoutSession>> loadHistory() => _loadHistory();

  // Match the history used for prefill: unresolved conflicts must not
  // provide a trusted previous result.
  @override
  Future<List<WorkoutSession>> loadReferenceHistory() =>
      _loadHistory(forPrefill: true);

  Future<List<WorkoutSession>> _loadHistory({bool forPrefill = false}) async {
    final store = _store;
    final payloads = forPrefill && store is SyncWorkoutStore
        ? [
            for (final record in (await store.readRecords()).values)
              if (!record.state.hidden &&
                  record.state != WorkoutSyncState.conflict &&
                  record.payload != null)
                record.payload!,
          ]
        : await store.readHistory();
    final sessions = payloads.map(decodeLocalWorkout).toList();
    if (sessions.any((session) => session.completedAt == null)) {
      throw const FormatException('Invalid completed workout');
    }
    return sessions..sort((a, b) {
      final time = b.completedAt!.compareTo(a.completedAt!);
      return time != 0 ? time : b.id.compareTo(a.id);
    });
  }

  @override
  Future<int> pendingDeletions() async {
    final store = _store;
    if (store is! SyncWorkoutStore) return 0;
    return (await store.readRecords()).values
        .where((record) => record.state == WorkoutSyncState.deletionPending)
        .length;
  }

  @override
  Future<void> deleteCompleted(
    WorkoutSession session, {
    required bool sync,
    required void Function() check,
  }) async {
    final store = _store;
    if (store is! SyncWorkoutStore || session.completedAt == null) {
      throw const InvalidWorkout();
    }
    for (var attempt = 0; attempt < 3; attempt++) {
      check();
      final old = (await store.readRecords())[session.id];
      check();
      if (old?.state.hidden ?? false) return;
      if (old == null ||
          old.payload == null ||
          old.state == WorkoutSyncState.conflict ||
          jsonEncode(decodeLocalWorkout(old.payload!).toMap()) !=
              jsonEncode(session.toMap())) {
        throw const StaleWorkout();
      }
      // Keep exact bytes only while a remote deletion is pending, so its
      // transaction can refuse a different remote record. Never display them.
      final next = (
        payload: sync ? old.payload : null,
        state: sync
            ? WorkoutSyncState.deletionPending
            : WorkoutSyncState.deleted,
        issue: null,
      );
      if (await store.applyRecords({session.id: (expected: old, next: next)})) {
        return;
      }
    }
    throw const StaleWorkout();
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
    final history = await loadReferenceHistory();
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
      return [
        for (final entry in entries)
          for (final set in entry.sets)
            WorkoutSet.fromMap({...set.toMap(), 'id': newWorkoutId()}),
      ];
    }
    return const [];
  }
}

WorkoutSession decodeLocalWorkout(String payload) =>
    WorkoutSession.fromMap(jsonDecode(payload) as Map<String, Object?>);

final _random = Random.secure();

String newWorkoutId() => List.generate(
  16,
  (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();
