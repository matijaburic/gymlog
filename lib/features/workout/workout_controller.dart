import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../sync/account_controller.dart';
import '../programs/workout_template.dart';
import '../programs/template_store.dart';
import '../sync/workout_sync.dart';
import 'exercise_catalog.dart';
import 'storage/workout_store.dart';
import 'workout_draft.dart';
import 'workout_repository.dart';
import 'workout_session.dart';

final workoutRepositoryProvider = Provider<WorkoutRepository>(
  (ref) => LocalWorkoutRepository(),
);

final _activeRepositoryProvider = Provider<WorkoutRepository?>((ref) {
  final access = ref.watch(workoutAccessProvider);
  if (access != null) return LocalWorkoutRepository(store: access.store);
  if (ref.watch(backendBootstrapProvider).configured) return null;
  return ref.watch(workoutRepositoryProvider);
});

final workoutHistoryProvider = FutureProvider.autoDispose<List<WorkoutSession>>(
  (ref) {
    final repository = ref.watch(_activeRepositoryProvider);
    ref.listen(
      syncViewProvider.select((view) => view.asData?.value.historyVersion),
      (previous, next) {
        if (previous != next && next != null) ref.invalidateSelf();
      },
    );
    return repository?.loadHistory() ?? Future.value(const []);
  },
);

// Use the exact access object as the cache key so a delayed result can never
// appear under a different account. Only completed, non-conflicting local
// records are used; sync invalidates this snapshot when recovery changes it.
final workoutReferenceHistoryProvider = FutureProvider.autoDispose
    .family<List<WorkoutSession>, WorkoutAccess?>((ref, access) async {
      if (!identical(ref.watch(workoutAccessProvider), access)) return const [];
      if (access?.closed ?? false) return const [];
      final repository = ref.watch(_activeRepositoryProvider);
      ref.listen(syncViewProvider, (previous, next) {
        final before = previous?.asData?.value;
        final after = next.asData?.value;
        if (after == null || !identical(after.access, access)) return;
        if (before == null ||
            !identical(before.access, access) ||
            before.historyVersion != after.historyVersion ||
            _conflictingWorkoutIdsChanged(before.records, after.records)) {
          ref.invalidateSelf();
        }
      });
      final history = await repository?.loadReferenceHistory() ?? const [];
      access?.check();
      return history;
    });

// Program availability uses a single scoped record snapshot, including
// hidden IDs. Refresh for both history updates and state-only conflicts.
final assignedWorkoutHistoryProvider = FutureProvider.autoDispose
    .family<AssignedHistorySnapshot, WorkoutAccess>((ref, access) async {
      if (!identical(ref.watch(workoutAccessProvider), access) ||
          access.closed ||
          access.coaching == null) {
        throw const SyncCancelled();
      }
      ref.listen(syncViewProvider, (previous, next) {
        final after = next.asData?.value;
        if (after != null && identical(after.access, access)) {
          ref.invalidateSelf();
        }
      });
      final result = await LocalWorkoutRepository(store: access.store)
          .loadAssignedHistory();
      access.check();
      return result;
    });

// A pending upload can become a conflict without changing historyVersion.
// Compare only conflict membership, not routine pending/confirmed updates.
bool _conflictingWorkoutIdsChanged(
  Map<String, WorkoutSyncState> before,
  Map<String, WorkoutSyncState> after,
) =>
    before.entries.any(
      (record) =>
          record.value.conflicting &&
          !(after[record.key]?.conflicting ?? false),
    ) ||
    after.entries.any(
      (record) =>
          record.value.conflicting &&
          !(before[record.key]?.conflicting ?? false),
    );

final workoutPendingDeletionsProvider = FutureProvider.autoDispose<int>((ref) {
  final repository = ref.watch(_activeRepositoryProvider);
  ref.listen(
    syncViewProvider.select((view) => view.asData?.value.historyVersion),
    (previous, next) {
      if (previous != next && next != null) ref.invalidateSelf();
    },
  );
  return repository?.pendingDeletions() ?? Future.value(0);
});

final deleteCompletedWorkoutProvider =
    Provider<Future<void> Function(WorkoutSession, WorkoutAccess?)>((ref) {
      final repository = ref.watch(_activeRepositoryProvider);
      return (session, access) async {
        void check() {
          if (!ref.mounted ||
              (access?.closed ?? false) ||
              !identical(ref.read(workoutAccessProvider), access) ||
              ref.read(accountTransitionProvider) != null ||
              repository == null) {
            throw const SyncCancelled();
          }
        }

        check();
        await repository!.deleteCompleted(
          session,
          sync: access?.uid != null,
          check: check,
        );
        // The operation is tied to the captured scope; after an identity switch,
        // the committed old-scope intent is resumed when that account returns.
        if (!ref.mounted ||
            (access?.closed ?? false) ||
            !identical(ref.read(workoutAccessProvider), access)) {
          return;
        }
        ref.invalidate(workoutHistoryProvider);
        ref.invalidate(workoutReferenceHistoryProvider(access));
        if (access != null) {
          ref.invalidate(assignedWorkoutHistoryProvider(access));
        }
        ref.invalidate(workoutPendingDeletionsProvider);
        if (access?.uid != null) {
          unawaited(ref.read(workoutSyncProvider)?.request());
        }
      };
    });

/// Capture the repository and activation at dialog launch. An edit never
/// writes the active draft and cannot switch accounts during a save.
final editCompletedWorkoutProvider =
    Provider<
      Future<void> Function(WorkoutSession, WorkoutDraft, WorkoutAccess?)
    >((ref) {
      final repository = ref.watch(_activeRepositoryProvider);
      return (original, draft, access) async {
        void check() {
          if (!ref.mounted ||
              (access?.closed ?? false) ||
              !identical(ref.read(workoutAccessProvider), access) ||
              ref.read(accountTransitionProvider) != null ||
              repository == null) {
            throw const SyncCancelled();
          }
        }

        check();
        await repository!.editCompleted(
          original,
          draft,
          sync: access?.uid != null,
          check: check,
        );
        if (!ref.mounted ||
            (access?.closed ?? false) ||
            !identical(ref.read(workoutAccessProvider), access)) {
          return;
        }
        ref.invalidate(workoutHistoryProvider);
        ref.invalidate(workoutReferenceHistoryProvider(access));
        if (access != null) {
          ref.invalidate(assignedWorkoutHistoryProvider(access));
        }
        if (access?.uid != null) {
          unawaited(ref.read(workoutSyncProvider)?.request());
        }
      };
    });

// This provider stays alive across routes, including while a write is pending.
final workoutProvider = NotifierProvider<WorkoutController, WorkoutView>(
  WorkoutController.new,
);

final scopedWorkoutProvider =
    NotifierProvider.family<WorkoutController, WorkoutView, WorkoutAccess>(
      WorkoutController.new,
    );

final accountTransitionProvider =
    NotifierProvider<AccountTransition, ({WorkoutAccess? access})?>(
      AccountTransition.new,
    );

class AccountTransition extends Notifier<({WorkoutAccess? access})?> {
  @override
  ({WorkoutAccess? access})? build() => null;

  Future<void> run(
    WorkoutAccess? access,
    WorkoutController? workout,
    Future<void> Function(bool saved) action,
  ) async {
    if (state != null ||
        !identical(ref.read(workoutAccessProvider), access) ||
        !identical(workout?._access, access)) {
      return;
    }
    state = (access: access);
    try {
      // The workout controller listens to this barrier. The caller captures
      // it before entering the transition to avoid a provider dependency cycle.
      final saved = workout == null || await workout._drainWrites();
      if (ref.mounted &&
          !(access?.closed ?? false) &&
          identical(ref.read(workoutAccessProvider), access)) {
        await action(saved);
      }
    } finally {
      if (ref.mounted) state = null;
    }
  }
}

enum WorkoutFailure { storage, stale, blockedUpgrade, outdatedStorage }

class WorkoutView {
  const WorkoutView({
    this.draft,
    this.loading = false,
    this.busy = false,
    this.saving = false,
    this.transitioning = false,
    this.showValidation = false,
    this.finished = false,
    this.failure,
  });

  final WorkoutDraft? draft;
  final bool loading;
  final bool busy;
  final bool saving;
  final bool transitioning;
  final bool showValidation;
  final bool finished;
  final WorkoutFailure? failure;

  bool get writable => !loading && !busy && !transitioning && failure == null;
}

class WorkoutController extends Notifier<WorkoutView> {
  WorkoutController([
    this._access,
    this._overrideRepository,
    this._linkedEditor = false,
    this._bindLinkedDrain,
    this._linkedLeaseActive,
  ]);

  final WorkoutAccess? _access;
  final WorkoutRepository? _overrideRepository;
  final bool _linkedEditor;
  final void Function(Future<bool> Function())? _bindLinkedDrain;
  final bool Function()? _linkedLeaseActive;
  Completer<void>? _operation;
  bool get _active =>
      ref.mounted &&
      !(_access?.closed ?? false) &&
      (_linkedLeaseActive?.call() ?? true) &&
      (_overrideRepository == null ||
          identical(ref.read(workoutAccessProvider), _access));

  bool _matchesTransition(({WorkoutAccess? access})? transition) =>
      transition != null && identical(transition.access, _access);

  bool get _transitioning =>
      _matchesTransition(ref.read(accountTransitionProvider));

  bool get _canEdit => _active && !_transitioning && state.writable;

  Future<bool> _drainWrites() async {
    // Let a newly created controller start its initial read before draining.
    await Future<void>.value();
    await _operation?.future;
    await _pendingWrite;
    return _failure == null;
  }

  /// An account/subject can close while a coalesced local write is in flight.
  /// Drain inputs accepted before closure against the captured store only;
  /// the closed activation cannot accept new input, display or request sync.
  Future<bool> _settleRetiredCoachingWrites() async {
    await _operation?.future;
    await _pendingWrite;
    if (_committed == null ||
        _draft == null ||
        identical(_committed!.draft, _draft)) {
      return true;
    }
    // A storage failure can be retried against the same committed CAS
    // base. Never overwrite another writer after a stale/upgrade error.
    if (_failure != null && _failure != WorkoutFailure.storage) return false;
    _failure = null;
    _retry = null;
    await _queueSave();
    return _failure == null && identical(_committed!.draft, _draft);
  }

  late WorkoutRepository _repository;
  DraftSnapshot? _committed;
  WorkoutDraft? _draft;
  Future<void>? _pendingWrite;
  Future<void> Function()? _retry;
  WorkoutFailure? _failure;
  bool _loading = true;
  bool _busy = false;
  bool _showValidation = false;
  bool _finished = false;

  @override
  WorkoutView build() {
    final access = _access;
    _repository =
        _overrideRepository ??
        (access == null
            ? ref.read(workoutRepositoryProvider)
            : LocalWorkoutRepository(store: access.store));
    _bindLinkedDrain?.call(_settleRetiredCoachingWrites);
    access?.bindCoachingLocalDrain(_settleRetiredCoachingWrites, () {
      if (ref.mounted) ref.invalidateSelf();
    });
    ref.listen(accountTransitionProvider.select(_matchesTransition), (_, _) {
      _publish();
    });
    unawaited(Future.microtask(_reload));
    return WorkoutView(loading: true, transitioning: _transitioning);
  }

  void _publish() {
    if (!_active) return;
    state = WorkoutView(
      draft: _draft,
      loading: _loading,
      busy: _busy,
      saving: _pendingWrite != null,
      transitioning: _transitioning,
      showValidation: _showValidation,
      finished: _finished,
      failure: _failure,
    );
  }

  void _recordFailure(Object error, Future<void> Function() retry) {
    _failure = switch (error) {
      StaleWorkout() => WorkoutFailure.stale,
      BlockedWorkoutUpgrade() => WorkoutFailure.blockedUpgrade,
      OutdatedWorkoutStorage() => WorkoutFailure.outdatedStorage,
      _ => WorkoutFailure.storage,
    };
    _retry = retry;
  }

  Future<void> reload() async {
    if (!_active || _transitioning) return;
    await _reload();
  }

  Future<void> _reload() async {
    if (!_active || _busy || _pendingWrite != null) return;
    final operation = _operation = Completer<void>();
    _loading = true;
    _busy = true;
    _failure = null;
    _retry = null;
    _publish();
    try {
      final current = await _repository.loadDraft();
      if (_draft?.session.id != current.draft?.session.id) {
        _showValidation = false;
        _finished = false;
      }
      _committed = current;
      _draft = current.draft;
    } catch (error) {
      _recordFailure(error, reload);
    } finally {
      _operation = null;
      operation.complete();
      _loading = false;
      _busy = false;
      _publish();
    }
  }

  Future<void> refreshOnEntry() async {
    if (_active &&
        state.writable &&
        _pendingWrite == null &&
        _committed != null) {
      await reload();
    }
  }

  Future<void> retry() async {
    if (!_active ||
        _transitioning ||
        _busy ||
        _pendingWrite != null ||
        _failure == WorkoutFailure.stale) {
      return;
    }
    final retry = _retry;
    _failure = null;
    _retry = null;
    _publish();
    await retry?.call();
  }

  Future<void> start() => _run(() async {
    if (_draft != null) return;
    _committed = await _repository.start(_committed!);
    _draft = _committed!.draft;
    _finished = false;
    _showValidation = false;
  }, retry: start);

  Future<void> startFromTemplate(
    WorkoutTemplate template, {
    String? assignedWorkoutId,
  }) => _run(
    () async {
      if (_draft != null) return;
      if (!template.canStartWith(ref.read(exerciseCatalogProvider))) {
        throw const InvalidWorkout();
      }
      if (assignedWorkoutId != null && _access?.coaching == null) {
        throw const InvalidWorkout();
      }
      if (assignedWorkoutId == null) {
        final backend = ref.read(backendBootstrapProvider).backend;
        final store = ref.read(scopedStoreFactoryProvider)(
          templateStorageKey(
            backend?.environment,
            backend?.project,
            _access?.uid,
          ),
        );
        await TemplateStore(store, () {
          if (!_active || _transitioning) throw const SyncCancelled();
        }).requireCurrent(template);
      }
      _committed = await _repository.startFromTemplate(
        _committed!,
        template,
        assignedWorkoutId: assignedWorkoutId,
      );
      _draft = _committed!.draft;
      _finished = false;
      _showValidation = false;
    },
    retry: () =>
        startFromTemplate(template, assignedWorkoutId: assignedWorkoutId),
  );

  Future<void> replaceExercises(Iterable<String> selectedIds) => _run(() async {
    final draft = _draft;
    if (draft == null) return;
    final selected = selectedIds.toSet();
    final existing = draft.session.exercises;
    final retained = existing.where((item) => selected.remove(item.exerciseId));
    final kept = retained.toList();
    final catalog = ref.read(exerciseCatalogProvider);
    final additions = [
      for (final id in selected)
        catalog.firstWhere((exercise) => exercise.id == id),
    ];
    if (additions.isEmpty && kept.length == existing.length) return;
    final prefilled = await _repository.prefill(additions);
    if (!_active) return;
    _draft = draft.withExercises([...kept, ...prefilled]);
    await _queueSave();
  }, retry: () => replaceExercises(selectedIds));

  /// These marks track the local workout in progress; they never synthesize
  /// measurements or change the completed-workout serialization.
  void toggleSetCompletion(String exerciseId, String setId) {
    final draft = _draft;
    if (!_canEdit || draft == null) return;
    final exercise = draft.session.exercises
        .where((entry) => entry.exerciseId == exerciseId)
        .firstOrNull;
    final set = exercise?.sets.where((set) => set.id == setId).firstOrNull;
    if (set == null || draft.problemFor(set) != null) return;
    final ids = {...draft.completedSetIds};
    if (!ids.remove(setId)) ids.add(setId);
    _draft = draft.withCompletedSetIds(ids);
    unawaited(_queueSave());
  }

  void toggleExerciseCompletion(String exerciseId) {
    final draft = _draft;
    if (!_canEdit || draft == null) return;
    final exercise = draft.session.exercises
        .where((entry) => entry.exerciseId == exerciseId)
        .firstOrNull;
    if (exercise == null) return;
    final eligible = exercise.sets
        .where((set) => draft.problemFor(set) == null)
        .map((set) => set.id)
        .toSet();
    if (eligible.isEmpty) return;
    final ids = {...draft.completedSetIds};
    if (ids.containsAll(eligible)) {
      ids.removeAll(eligible);
    } else {
      ids.addAll(eligible);
    }
    _draft = draft.withCompletedSetIds(ids);
    unawaited(_queueSave());
  }

  void addSet(String exerciseId) {
    final draft = _draft;
    if (!_canEdit || draft == null) return;
    final exercise = draft.session.exercises
        .where((entry) => entry.exerciseId == exerciseId)
        .firstOrNull;
    if (exercise == null) return;

    final weight = exercise.sets.isEmpty
        ? draft.compactInputs[exerciseId]?.weight ??
              draft.compactFor(exercise)?.weight ??
              ''
        : '';
    final set = WorkoutSet(
      id: newWorkoutId(),
      weightKg: parseMeasurement(SetField.weight, weight).value?.toDouble(),
    );
    _changeSets(
      exerciseId,
      (sets) => [...sets, set],
      editedInputs: weight.isEmpty
          ? null
          : {
              ...draft.inputs,
              set.id: {SetField.weight.key: weight},
            },
      editedCompactInputs: exercise.sets.isEmpty
          ? ({...draft.compactInputs}..remove(exerciseId))
          : null,
    );
  }

  void removeSet(String exerciseId, String setId) =>
      _changeSets(exerciseId, (sets) => sets.where((set) => set.id != setId));

  void editSet(String exerciseId, String setId, SetField field, String text) {
    if (!_canEdit) return;
    final value = parseMeasurement(field, text).value;
    _changeSets(
      exerciseId,
      (sets) => [
        for (final set in sets)
          if (set.id == setId)
            WorkoutSet.fromMap({...set.toMap(), field.key: value})
          else
            set,
      ],
      editedInputs: {
        ..._draft!.inputs,
        setId: {...?_draft!.inputs[setId], field.key: text},
      },
    );
  }

  void editSetMetadata(
    String exerciseId,
    String setId,
    String key,
    String? value,
  ) {
    if (!_canEdit) return;
    if (!{
      'resistanceBand',
      'resistanceMode',
      'notes',
      'carryKettlebellCount',
      'carryLaterality',
      'carryPosition',
    }.contains(key)) {
      return;
    }
    if (value != null && value.trim().isNotEmpty) {
      final valid = switch (key) {
        'carryKettlebellCount' => const {'1', '2'}.contains(value),
        'carryLaterality' => CarryLaterality.values.any((e) => e.name == value),
        'carryPosition' => CarryPosition.values.any((e) => e.name == value),
        'resistanceMode' => ResistanceMode.values.any((e) => e.name == value),
        'resistanceBand' => value.length <= 200,
        'notes' => value.length <= 4096,
        _ => false,
      };
      if (!valid) return;
    }
    final Object? stored = value == null || value.trim().isEmpty
        ? null
        : key == 'carryKettlebellCount'
        ? int.parse(value)
        : value;
    _changeSets(
      exerciseId,
      (sets) => [
        for (final set in sets)
          if (set.id == setId)
            WorkoutSet.fromMap({...set.toMap(), key: stored})
          else
            set,
      ],
    );
  }

  void editCompact(
    String exerciseId,
    String text, {
    int? repetitionIndex,
    SetField primary = SetField.repetitions,
    bool sharedWeight = true,
  }) {
    final draft = _draft;
    if (!_canEdit || draft == null) return;
    final exercise = draft.session.exercises
        .where((entry) => entry.exerciseId == exerciseId)
        .firstOrNull;
    if (exercise == null) return;
    final compact = draft.compactFor(
      exercise,
      primary: primary,
      sharedWeight: sharedWeight,
    );
    if (compact == null) return;

    final slots = compact.slots.toList();
    if (!sharedWeight && repetitionIndex == null) return;
    final weight = repetitionIndex == null ? text : compact.weight;
    if (repetitionIndex != null) {
      if (text.trim().isEmpty) {
        slots[repetitionIndex] = null;
      } else {
        slots[repetitionIndex] ??= newWorkoutId();
      }
    }
    final oldSets = {for (final set in exercise.sets) set.id: set};
    final parsedWeight = parseMeasurement(SetField.weight, weight).value;
    final inputs = {...draft.inputs};
    final sets = <WorkoutSet>[];
    for (final (index, id) in slots.indexed) {
      if (id == null) continue;
      final primaryText = index == repetitionIndex
          ? text
          : draft.textFor(oldSets[id]!, primary);
      final set = WorkoutSet.fromMap({
        'id': id,
        if (sharedWeight) 'weightKg': parsedWeight?.toDouble(),
        primary.key: parseMeasurement(primary, primaryText).value,
      });
      sets.add(set);
      inputs[id] = {
        if (sharedWeight) SetField.weight.key: weight,
        primary.key: primaryText,
      };
    }
    _changeSets(
      exerciseId,
      (_) => sets,
      editedInputs: inputs,
      editedCompactInputs: {
        ...draft.compactInputs,
        exerciseId: CompactExerciseInput(weight, slots, primary: primary),
      },
    );
  }

  /// Update just the primary measurement in a compact slot with noncompact measurements.
  /// Unlike editCompact, this never reconstructs an existing set from only
  /// the visible fields. Clearing the primary measurement keeps any other saved measurement.
  void editRetainedPrimary(
    String exerciseId,
    int index,
    String text,
    SetField primary,
  ) {
    if (primary != SetField.duration && primary != SetField.repetitions) return;
    final draft = _draft;
    if (!_canEdit || draft == null) return;
    final exercise = draft.session.exercises
        .where((entry) => entry.exerciseId == exerciseId)
        .firstOrNull;
    if (exercise == null) return;
    final compact = draft.retainedPrimarySlots(exercise, primary);
    if (compact == null || index < 0 || index >= compact.slots.length) return;
    final slots = compact.slots.toList();
    final oldId = slots[index];
    if (oldId == null && text.trim().isEmpty) return;
    final oldSets = {for (final set in exercise.sets) set.id: set};
    final id = oldId ?? newWorkoutId();
    final oldSet = oldSets[id];
    final extra =
        oldSet != null &&
        (oldSet.toMap().entries.any(
              (entry) =>
                  entry.key != 'id' &&
                  entry.key != primary.key &&
                  entry.value != null,
            ) ||
            (draft.inputs[id]?.entries.any(
                  (entry) => entry.key != primary.key && entry.value.isNotEmpty,
                ) ??
                false));
    final keep = text.trim().isNotEmpty || extra;
    slots[index] = keep ? id : null;
    final updated = WorkoutSet.fromMap({
      ...?(oldSet?.toMap()),
      'id': id,
      primary.key: parseMeasurement(primary, text).value,
    });
    final inputs = {
      ...draft.inputs,
      id: {...?draft.inputs[id], primary.key: text},
    };
    _changeSets(
      exerciseId,
      (_) => [
        for (final slot in slots)
          if (slot != null) slot == id ? updated : oldSets[slot]!,
      ],
      editedInputs: inputs,
      editedCompactInputs: {
        ...draft.compactInputs,
        exerciseId: CompactExerciseInput(
          compact.weight,
          slots,
          primary: primary,
        ),
      },
    );
  }

  void _changeSets(
    String exerciseId,
    Iterable<WorkoutSet> Function(List<WorkoutSet>) change, {
    Map<String, Map<String, String>>? editedInputs,
    Map<String, CompactExerciseInput>? editedCompactInputs,
  }) {
    if (!_canEdit || _draft == null) return;
    final draft = _draft!;
    _draft = draft.withExercises(
      [
        for (final entry in draft.session.exercises)
          if (entry.exerciseId == exerciseId)
            WorkoutExercise(
              exerciseId: entry.exerciseId,
              exerciseName: entry.exerciseName,
              notes: entry.notes,
              sets: change(entry.sets),
            )
          else
            entry,
      ],
      editedInputs: editedInputs,
      editedCompactInputs: editedCompactInputs,
    );
    unawaited(_queueSave());
  }

  /// Only the isolated completed editor exposes deliberate note editing.
  void editWorkoutNotes(String notes) {
    final draft = _draft;
    if (!_canEdit ||
        _overrideRepository == null ||
        draft == null ||
        notes.length > 4096) {
      return;
    }
    _draft = WorkoutDraft(
      WorkoutSession(
        id: draft.session.id,
        startedAt: draft.session.startedAt,
        linkedAuthor: draft.session.linkedAuthor,
        exercises: draft.session.exercises,
        notes: notes.isEmpty ? null : notes,
      ),
      inputs: draft.inputs,
      compactInputs: draft.compactInputs,
      plannedTemplate: draft.plannedTemplate,
      completedSetIds: draft.completedSetIds,
    );
    unawaited(_queueSave());
  }

  Future<void> discard(WorkoutDraft confirmed) => _run(() async {
    // The confirmation belongs to this exact draft, not a later reload/edit.
    if (!identical(_draft, confirmed) || _transitioning) return;
    _committed = await _repository.discard(_committed!);
    _draft = null;
    _showValidation = false;
    _finished = false;
  }, retry: () => discard(confirmed));

  Future<void> finish() => _run(() async {
    final draft = _draft;
    if (draft == null) return;
    _showValidation = true;
    if (!draft.canFinish) return;
    try {
      _committed = await _repository.finish(_committed!);
    } on InvalidWorkout {
      return;
    }
    _draft = null;
    _showValidation = false;
    _finished = true;
    if (_active && !_linkedEditor) {
      ref.invalidate(workoutHistoryProvider);
      ref.invalidate(workoutReferenceHistoryProvider(_access));
      if (_access != null) {
        ref.invalidate(assignedWorkoutHistoryProvider(_access));
      }
      if (_access?.uid != null &&
          identical(ref.read(workoutAccessProvider), _access)) {
        unawaited(ref.read(workoutSyncProvider)?.request());
      }
    }
  }, retry: finish);

  Future<void> _run(
    Future<void> Function() action, {
    required Future<void> Function() retry,
  }) async {
    if (!_canEdit || _committed == null) return;
    final operation = _operation = Completer<void>();
    _busy = true;
    _publish();
    try {
      await _pendingWrite;
      if (_failure == null && _active) await action();
    } catch (error) {
      _recordFailure(error, retry);
    } finally {
      _operation = null;
      operation.complete();
      _busy = false;
      _publish();
    }
  }

  Future<void> _queueSave() {
    final pending = _pendingWrite ??= Future.microtask(_save);
    _publish();
    return pending;
  }

  Future<void> _save() async {
    try {
      // Keep at most one active write and persist the newest snapshot next.
      while ((_active || _access?.coaching != null || _linkedEditor) &&
          !identical(_committed!.draft, _draft)) {
        _committed = await _repository.save(_committed!, _draft!);
      }
    } catch (error) {
      _recordFailure(error, _queueSave);
    } finally {
      _pendingWrite = null;
      _publish();
    }
  }
}
