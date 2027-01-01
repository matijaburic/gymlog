import 'dart:convert';
import 'dart:math';

import '../sync/workout_wire.dart';
import '../programs/workout_template.dart';
import 'exercise.dart';
import 'workout_edit_intent.dart';
import 'storage/workout_store.dart';
import 'storage/workout_store_native.dart'
    if (dart.library.js_interop) 'storage/workout_store_web.dart';
import 'workout_draft.dart';
import 'workout_session.dart';

typedef AssignedHistorySnapshot = ({
  Set<String> occupiedIds,
  Set<String> pendingIds,
  List<WorkoutSession> completed,
});

typedef DraftSnapshot = ({int revision, WorkoutDraft? draft});

abstract interface class WorkoutRepository {
  Future<DraftSnapshot> loadDraft();
  Future<List<WorkoutSession>> loadHistory();
  Future<List<WorkoutSession>> loadReferenceHistory();
  Future<int> pendingDeletions();
  Future<void> editCompleted(
    WorkoutSession original,
    WorkoutDraft draft, {
    required bool sync,
    required void Function() check,
  });
  Future<void> deleteCompleted(
    WorkoutSession session, {
    required bool sync,
    required void Function() check,
  });
  Future<DraftSnapshot> start(DraftSnapshot expected);
  Future<DraftSnapshot> startFromTemplate(
    DraftSnapshot expected,
    WorkoutTemplate template, {
    String? assignedWorkoutId,
  });
  Future<DraftSnapshot> save(DraftSnapshot expected, WorkoutDraft draft);
  Future<DraftSnapshot> discard(DraftSnapshot expected);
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

  /// One scoped snapshot distinguishes missing rows from hidden/conflicting
  /// records. Unknown or invalid records also occupy their reserved IDs.
  Future<AssignedHistorySnapshot> loadAssignedHistory() async {
    final store = _store;
    if (store is! SyncWorkoutStore) throw const InvalidWorkout();
    final rows = await store.readRecords();
    return (
      occupiedIds: Set.unmodifiable(rows.keys),
      pendingIds: Set.unmodifiable(
        rows.entries
            .where(
              (e) =>
                  e.value.state == WorkoutSyncState.pending ||
                  e.value.state == WorkoutSyncState.editPending,
            )
            .map((e) => e.key),
      ),
      completed: await _loadHistory(
        forPrefill: true,
        snapshot: {
          for (final entry in rows.entries)
            if (entry.value.state != WorkoutSyncState.rejected)
              entry.key: entry.value,
        },
      ),
    );
  }

  Future<List<WorkoutSession>> _loadHistory({
    bool forPrefill = false,
    Map<String, StoredWorkout>? snapshot,
  }) async {
    final store = _store;
    final sessions = <WorkoutSession>[];
    if (store is SyncWorkoutStore) {
      for (final entry in (snapshot ?? await store.readRecords()).entries) {
        final row = entry.value;
        if (row.state.hidden ||
            row.issue == 'local-invalid' ||
            row.payload == null ||
            (forPrefill && row.state.conflicting)) {
          continue;
        }
        if (row.state == WorkoutSyncState.editPending ||
            row.state == WorkoutSyncState.editConflict) {
          try {
            final intent = WorkoutEditIntent.decode(
              jsonDecode(row.payload!) as Map<String, Object?>,
            );
            if (row.state == WorkoutSyncState.editPending) {
              sessions.add(intent.validate('local', entry.key).next);
            } else if (intent.conflicted) {
              sessions.add(
                decodeDeletionIntent(
                  intent.visiblePayload,
                  uid: 'local',
                  id: entry.key,
                ),
              );
            }
          } catch (_) {
            // Corrupt edit bytes remain untouched for sync quarantine. A
            // malformed edit must not block other completed workout reads.
          }
        } else {
          sessions.add(decodeLocalWorkout(row.payload!));
        }
      }
    } else {
      sessions.addAll((await store.readHistory()).map(decodeLocalWorkout));
    }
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
    if (store is! SyncWorkoutStore ||
        session.completedAt == null ||
        session.linkedAuthor != null) {
      throw const InvalidWorkout();
    }
    for (var attempt = 0; attempt < 3; attempt++) {
      check();
      final old = (await store.readRecords())[session.id];
      check();
      if (old?.state.hidden ?? false) return;
      if (old == null ||
          old.payload == null ||
          old.state.conflicting ||
          old.state == WorkoutSyncState.editPending ||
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
  Future<void> editCompleted(
    WorkoutSession original,
    WorkoutDraft draft, {
    required bool sync,
    required void Function() check,
  }) async {
    final store = _store;
    if (store is! SyncWorkoutStore ||
        !draft.canFinish ||
        original.linkedAuthor != null ||
        draft.session.linkedAuthor != null ||
        original.completedAt == null ||
        original.id != draft.session.id ||
        original.startedAt != draft.session.startedAt) {
      throw const InvalidWorkout();
    }
    check();
    final old = (await store.readRecords())[original.id];
    check();
    if (old == null ||
        old.payload == null ||
        old.state.editingBlocked ||
        (sync &&
            old.state != WorkoutSyncState.confirmed &&
            old.state != WorkoutSyncState.pending) ||
        (!sync && old.state != WorkoutSyncState.local)) {
      throw const StaleWorkout();
    }
    final base = decodeDeletionIntent(
      old.payload!,
      uid: 'local',
      id: original.id,
    );
    if (!equivalentWorkouts(base, original)) throw const StaleWorkout();
    // The edit draft never changes the original identity or completed date.
    final edits = WorkoutSession(
      id: original.id,
      startedAt: original.startedAt,
      completedAt: original.completedAt,
      exercises: draft.session.exercises,
      notes: draft.session.notes,
    );
    if (equivalentWorkouts(WorkoutSession.fromMap(base.contentMap()), edits)) {
      return;
    }
    final revised = revisedWorkout(base, edits);
    final payload = jsonEncode(revised.toMap());
    if (sync) encodeWorkout(revised, 'local');
    final next = (
      payload: sync
          ? WorkoutEditIntent(
              basePayload: old.payload!,
              nextPayload: payload,
              allowCreate: old.state == WorkoutSyncState.pending,
            ).encode()
          : payload,
      state: sync ? WorkoutSyncState.editPending : WorkoutSyncState.local,
      issue: null,
    );
    check();
    if (!await store.applyRecords({original.id: (expected: old, next: next)})) {
      throw const StaleWorkout();
    }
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
  Future<DraftSnapshot> startFromTemplate(
    DraftSnapshot expected,
    WorkoutTemplate template, {
    String? assignedWorkoutId,
  }) async {
    if (expected.draft != null || template.archived) throw const StaleWorkout();
    if (assignedWorkoutId != null) {
      if (assignedWorkoutId.isEmpty || _store is! SyncWorkoutStore) {
        throw const StaleWorkout();
      }
    }
    return _write(
      expected,
      WorkoutDraft(
        WorkoutSession(
          id: assignedWorkoutId ?? newWorkoutId(),
          startedAt: _now(),
          exercises: template.blankActualExercises(),
        ),
        plannedTemplate: template,
      ),
      requireUnusedRecordId: assignedWorkoutId,
    );
  }

  /// Separate authorized linked-client draft; the actual measurements start
  /// empty, just as a normal assigned-day workout. Existing pending IDs are
  /// protected by the same atomic CAS used in trainer history.
  Future<DraftSnapshot> startLinked(
    DraftSnapshot expected,
    WorkoutTemplate template,
    String workoutId,
    LinkedWorkoutAuthor author,
  ) async {
    if (expected.draft != null ||
        template.archived ||
        _store is! SyncWorkoutStore ||
        workoutId.isEmpty) {
      throw const StaleWorkout();
    }
    readLinkedWorkoutAuthor(linkedWorkoutAuthorMap(author));
    return _write(
      expected,
      WorkoutDraft(
        WorkoutSession(
          id: workoutId,
          startedAt: _now(),
          exercises: template.blankActualExercises(),
          linkedAuthor: author,
        ),
        plannedTemplate: template,
      ),
      requireUnusedRecordId: workoutId,
    );
  }

  @override
  Future<DraftSnapshot> save(DraftSnapshot expected, WorkoutDraft draft) {
    if (expected.draft?.session.id != draft.session.id ||
        expected.draft?.session.linkedAuthor != draft.session.linkedAuthor) {
      throw const StaleWorkout();
    }
    return _write(expected, draft);
  }

  @override
  Future<DraftSnapshot> discard(DraftSnapshot expected) {
    if (expected.draft == null) throw const StaleWorkout();
    // Clear only the active slot using the same store revision/ID CAS.
    // No completed record, tombstone or synchronization write is created.
    return _write(expected, null);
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
    final completed = WorkoutSession(
      id: session.id,
      startedAt: session.startedAt,
      completedAt: _now(),
      linkedAuthor: session.linkedAuthor,
      notes: session.notes,
      exercises: session.exercises,
    );
    if (completed.linkedAuthor != null) {
      try {
        encodeLinkedWorkout(completed);
      } on FormatException {
        throw const InvalidWorkout();
      }
    }
    return _write(current, null, completed: completed);
  }

  Future<DraftSnapshot> _write(
    DraftSnapshot expected,
    WorkoutDraft? draft, {
    WorkoutSession? completed,
    String? requireUnusedRecordId,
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
      requireUnusedRecordId: requireUnusedRecordId,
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

WorkoutSession decodeLocalWorkout(String payload) {
  final data = jsonDecode(payload) as Map<String, Object?>;
  if (data.containsKey('editIntent')) {
    final intent = WorkoutEditIntent.decode(data);
    return WorkoutSession.fromMap(
      jsonDecode(intent.visiblePayload) as Map<String, Object?>,
    );
  }
  return WorkoutSession.fromMap(data);
}

final _random = Random.secure();

String newWorkoutId() => List.generate(
  16,
  (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();
