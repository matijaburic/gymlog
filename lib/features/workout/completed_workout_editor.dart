import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../sync/account_controller.dart';
import '../programs/workout_template.dart';
import 'editor_profile.dart';
import 'exercise.dart';
import 'exercise_catalog.dart';
import 'exercise_picker.dart';
import 'storage/workout_store.dart';
import 'workout_controller.dart';
import 'workout_draft.dart';
import 'workout_exercise_editor.dart';
import 'workout_repository.dart';
import 'workout_session.dart';

/// The ordinary editor is reused with a completely separate transient draft.
/// Its autosave never writes the active workout slot or completed history.
class CompletedEditDraftRepository implements WorkoutRepository {
  CompletedEditDraftRepository(this.original, this.commit)
    : _snapshot = (
        revision: 0,
        draft: WorkoutDraft(
          WorkoutSession(
            id: original.id,
            startedAt: original.startedAt,
            notes: original.notes,
            exercises: original.exercises,
          ),
        ),
      );

  final WorkoutSession original;
  final Future<void> Function(WorkoutDraft draft) commit;
  DraftSnapshot _snapshot;

  void _expect(DraftSnapshot expected) {
    if (expected.revision != _snapshot.revision ||
        expected.draft?.session.id != _snapshot.draft?.session.id) {
      throw const StaleWorkout();
    }
  }

  @override
  Future<DraftSnapshot> loadDraft() async => _snapshot;

  @override
  Future<DraftSnapshot> save(DraftSnapshot expected, WorkoutDraft draft) async {
    _expect(expected);
    if (draft.session.id != original.id) throw const StaleWorkout();
    return _snapshot = (revision: expected.revision + 1, draft: draft);
  }

  @override
  Future<DraftSnapshot> discard(DraftSnapshot expected) =>
      throw const InvalidWorkout();

  @override
  Future<DraftSnapshot> finish(DraftSnapshot expected) async {
    _expect(expected);
    final draft = _snapshot.draft;
    if (draft == null || !draft.canFinish) throw const InvalidWorkout();
    await commit(draft);
    return _snapshot = (revision: expected.revision + 1, draft: null);
  }

  // Adding a historical exercise must never invent a recorded result by
  // prefilling from a different workout (including the active draft).
  @override
  Future<List<WorkoutExercise>> prefill(List<Exercise> exercises) async => [
    for (final exercise in exercises)
      WorkoutExercise(exerciseId: exercise.id, exerciseName: exercise.name),
  ];

  @override
  Future<DraftSnapshot> start(DraftSnapshot expected) =>
      throw const InvalidWorkout();
  @override
  Future<DraftSnapshot> startFromTemplate(
    DraftSnapshot expected,
    WorkoutTemplate template, {
    String? assignedWorkoutId,
  }) => throw const InvalidWorkout();
  @override
  Future<List<WorkoutSession>> loadHistory() => throw const InvalidWorkout();
  @override
  Future<List<WorkoutSession>> loadReferenceHistory() =>
      throw const InvalidWorkout();
  @override
  Future<int> pendingDeletions() => throw const InvalidWorkout();
  @override
  Future<void> deleteCompleted(
    WorkoutSession session, {
    required bool sync,
    required void Function() check,
  }) => throw const InvalidWorkout();
  @override
  Future<void> editCompleted(
    WorkoutSession original,
    WorkoutDraft draft, {
    required bool sync,
    required void Function() check,
  }) => throw const InvalidWorkout();
}

class _EditScope {
  _EditScope(this.access, this.repository);
  final WorkoutAccess? access;
  final CompletedEditDraftRepository repository;
}

final _editProvider = NotifierProvider.autoDispose
    .family<WorkoutController, WorkoutView, _EditScope>(
      (scope) => WorkoutController(scope.access, scope.repository),
    );

Future<bool?> showCompletedWorkoutEditor(
  BuildContext context,
  WorkoutSession original,
  WorkoutAccess? access,
  Future<void> Function(WorkoutDraft) commit,
) {
  final scope = _EditScope(
    access,
    CompletedEditDraftRepository(original, commit),
  );
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Dialog.fullscreen(child: _CompletedWorkoutEditor(scope)),
  );
}

/// Each nested route must independently observe the captured account. A
/// dialog lives on a separate Navigator route: masking only its parent editor
/// would leave the old selection or confirmation visible above the new account.
class _EditDialogGuard extends ConsumerStatefulWidget {
  const _EditDialogGuard({required this.access, required this.builder});
  final WorkoutAccess? access;
  final WidgetBuilder builder;

  @override
  ConsumerState<_EditDialogGuard> createState() => _EditDialogGuardState();
}

class _EditDialogGuardState extends ConsumerState<_EditDialogGuard> {
  bool _invalidated = false;

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(workoutAccessProvider);
    final transition = ref.watch(accountTransitionProvider);
    _invalidated |=
        !identical(access, widget.access) ||
        (widget.access?.closed ?? false) ||
        transition != null;
    if (!_invalidated) return widget.builder(context);
    // Remove the protected subtree immediately. Never unmask an old dialog,
    // including after a same-UID reactivation or a cancelled account change.
    return AlertDialog(
      content: const Text('Pristup treningu više nije dostupan.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Zatvori'),
        ),
      ],
    );
  }
}

class _CompletedWorkoutEditor extends ConsumerStatefulWidget {
  const _CompletedWorkoutEditor(this.scope);
  final _EditScope scope;

  @override
  ConsumerState<_CompletedWorkoutEditor> createState() =>
      _CompletedWorkoutEditorState();
}

class _CompletedWorkoutEditorState
    extends ConsumerState<_CompletedWorkoutEditor> {
  bool get _active =>
      mounted &&
      !(widget.scope.access?.closed ?? false) &&
      identical(ref.read(workoutAccessProvider), widget.scope.access) &&
      ref.read(accountTransitionProvider) == null;

  Future<void> _pick(WorkoutDraft draft, WorkoutController controller) async {
    if (!_active) return;
    final access = widget.scope.access;
    final selected = await showExercisePicker(
      context,
      catalog: ref.read(exerciseCatalogProvider),
      selected: draft.session.exercises,
      routeGuard: (builder) =>
          _EditDialogGuard(access: access, builder: builder),
    );
    if (!_active || selected == null) return;
    final ids = selected.map((e) => e.exerciseId).toSet();
    final removed = draft.session.exercises.where(
      (e) => !ids.contains(e.exerciseId),
    );
    if (removed.isNotEmpty && !await _confirmRemoval(removed)) return;
    if (_active) await controller.replaceExercises(ids);
  }

  Future<bool> _confirmRemoval(Iterable<WorkoutExercise> removed) async {
    final access = widget.scope.access;
    return await showDialog<bool>(
          context: context,
          builder: (_) => _EditDialogGuard(
            access: access,
            builder: (context) => AlertDialog(
              title: const Text('Ukloniti vježbe?'),
              content: SingleChildScrollView(
                child: Text(
                  'Iz ovih vježbi uklonit će se zapisi u novoj verziji treninga.\n\n'
                  '${removed.map((exercise) => exercise.exerciseName).join('\n')}',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Odustani'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Ukloni'),
                ),
              ],
            ),
          ),
        ) ??
        false;
  }

  Future<void> _remove(
    WorkoutDraft draft,
    WorkoutExercise exercise,
    WorkoutController controller,
  ) async {
    if (!_active || !await _confirmRemoval([exercise]) || !_active) return;
    await controller.replaceExercises(
      draft.session.exercises
          .where((entry) => entry.exerciseId != exercise.exerciseId)
          .map((entry) => entry.exerciseId),
    );
  }

  Future<void> _save(WorkoutDraft draft, WorkoutController controller) async {
    if (!_active) return;
    if (!draft.canFinish) {
      await controller
          .finish(); // validation only; the repository is not called
      return;
    }
    final access = widget.scope.access;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _EditDialogGuard(
        access: access,
        builder: (context) => AlertDialog(
          title: const Text('Spremiti izmjene treninga?'),
          content: const Text(
            'Datum treninga ostaje isti. Izmjene će se prikazati u povijesti i napretku.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Odustani'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Spremi izmjene'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !_active) return;
    await controller.finish();
    if (mounted && _active && ref.read(_editProvider(widget.scope)).finished) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(workoutAccessProvider);
    final transitioning = ref.watch(accountTransitionProvider) != null;
    // Never leave an old account's historical measurements visible in a modal
    // after an asynchronous auth transition or a same-UID new activation.
    if (!identical(access, widget.scope.access) || (access?.closed ?? false)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Uredi trening')),
        body: const Center(child: Text('Pristup treningu više nije dostupan.')),
      );
    }
    final provider = _editProvider(widget.scope);
    final view = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final draft = view.draft;
    final enabled = view.writable && !transitioning;
    final original = widget.scope.repository.original;
    final date = MaterialLocalizations.of(context)
        .formatFullDate(original.completedAt!.toLocal());
    return PopScope(
      canPop: !view.busy && !view.saving,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Uredi trening'),
          leading: IconButton(
            tooltip: 'Odustani od izmjena',
            onPressed: view.busy || view.saving
                ? null
                : () => Navigator.pop(context),
            icon: const Icon(Icons.close),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: view.loading
                  ? const CircularProgressIndicator()
                  : ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.all(16),
                      children: [
                        Text(
                          date,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (view.failure != null) ...[
                          const SizedBox(height: 8),
                          const WorkoutValidationMessage(
                            'Izmjene nisu spremljene. Zapis se možda promijenio; zatvori uređivanje i ponovno otvori aktualni trening.',
                          ),
                        ],
                        if (draft != null) ...[
                          const SizedBox(height: 12),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: FilledButton.icon(
                              onPressed: enabled
                                  ? () => _pick(draft, controller)
                                  : null,
                              icon: const Icon(Icons.edit_outlined),
                              label: const Text('Uredi odabir vježbi'),
                            ),
                          ),
                          for (final exercise in draft.session.exercises)
                            WorkoutExerciseEditor(
                              key: ValueKey(exercise.exerciseId),
                              exercise: exercise,
                              profile: EditorProfile(
                                ref
                                        .watch(exerciseCatalogProvider)
                                        .where(
                                          (entry) =>
                                              entry.id == exercise.exerciseId,
                                        )
                                        .firstOrNull
                                        ?.measurementProfile ??
                                    MeasurementProfile.strength,
                              ),
                              draft: draft,
                              view: view,
                              controller: controller,
                              showCompletion: false,
                              onRemove: () =>
                                  _remove(draft, exercise, controller),
                            ),
                          ExpansionTile(
                            title: const Text('Bilješke (neobavezno)'),
                            children: [
                              TextFormField(
                                initialValue: draft.session.notes ?? '',
                                enabled: enabled,
                                decoration: const InputDecoration(
                                  labelText: 'Bilješke treninga',
                                  border: OutlineInputBorder(),
                                ),
                                onChanged: controller.editWorkoutNotes,
                                maxLength: 4096,
                                maxLines: 5,
                              ),
                            ],
                          ),
                          if (view.showValidation && !draft.canFinish)
                            const WorkoutValidationMessage(
                              'Dodaj barem jednu vježbu i ispravi sve označene serije.',
                            ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: enabled
                                ? () => _save(draft, controller)
                                : null,
                            icon: const Icon(Icons.check),
                            label: const Text('Spremi trening'),
                          ),
                        ],
                        if (view.busy)
                          const Center(child: CircularProgressIndicator()),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
