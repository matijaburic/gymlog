import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/destination.dart';
import '../../shared/empty_panel.dart';
import '../profile/account_status.dart';
import '../programs/template_dialog.dart';
import '../programs/program_dialog.dart';
import '../sync/account_controller.dart';
import '../trainer/personal_workout_share_dialog.dart';
import '../trainer/personal_workout_sharing.dart';
import 'workout_repository.dart';
import 'exercise_catalog.dart';
import 'exercise.dart';
import 'editor_profile.dart';
import 'exercise_picker.dart';
import 'workout_controller.dart';
import 'workout_draft.dart';
import 'workout_exercise_editor.dart';
import 'workout_session.dart';
import 'workout_previous_result.dart';

class WorkoutScreen extends ConsumerWidget {
  const WorkoutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountProvider);
    final access = ref.watch(workoutAccessProvider);
    if (access != null) {
      return _ActiveWorkoutScreen(
        key: ObjectKey(access),
        access: access,
        provider: scopedWorkoutProvider(access),
      );
    }
    if (!ref.watch(backendBootstrapProvider).configured) {
      return _ActiveWorkoutScreen(provider: workoutProvider);
    }
    return WorkoutAccountGate(status: account.status);
  }
}

class _ActiveWorkoutScreen extends ConsumerStatefulWidget {
  const _ActiveWorkoutScreen({super.key, this.access, required this.provider});

  final WorkoutAccess? access;
  final NotifierProvider<WorkoutController, WorkoutView> provider;

  @override
  ConsumerState<_ActiveWorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends ConsumerState<_ActiveWorkoutScreen> {
  bool get _active => mounted && !(widget.access?.closed ?? false);

  bool get _canEdit => _active && ref.read(widget.provider).writable;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_active) ref.read(widget.provider.notifier).refreshOnEntry();
    });
  }

  Future<void> _finish(WorkoutDraft draft) async {
    if (!_canEdit) return;
    await ref.read(widget.provider.notifier).finish();
    final access = widget.access;
    if (!_active ||
        !ref.read(widget.provider).finished ||
        access == null ||
        access.uid == null ||
        access.coaching != null ||
        !identical(ref.read(workoutAccessProvider), access)) {
      return;
    }
    try {
      final targets = await ref.read(
        personalShareTargetsProvider(access).future,
      );
      if (!_active ||
          !targets.any((target) => target.canCreate) ||
          !identical(ref.read(workoutAccessProvider), access)) {
        return;
      }
      final history = await LocalWorkoutRepository(store: access.store)
          .loadHistory();
      if (!mounted ||
          !_active ||
          !ref.read(widget.provider).finished ||
          !identical(ref.read(workoutAccessProvider), access)) {
        return;
      }
      final actual = history
          .where((row) => row.id == draft.session.id)
          .firstOrNull;
      if (actual != null) {
        await showPersonalWorkoutSharing(context, access, [
          actual,
        ], justFinished: true);
      }
    } catch (_) {
      if (mounted &&
          _active &&
          identical(ref.read(workoutAccessProvider), access)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Trening je spremljen. Dijeljenje možeš potvrditi naknadno u Povijesti.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _pick(WorkoutDraft draft) async {
    if (!_canEdit) return;
    final exercises = draft.session.exercises;
    final selected = await showExercisePicker(
      context,
      catalog: ref.read(exerciseCatalogProvider),
      selected: exercises,
    );
    if (!_canEdit || selected == null) return;
    final ids = selected.map((exercise) => exercise.exerciseId).toSet();
    final removed = exercises.where((item) => !ids.contains(item.exerciseId));
    if (await _confirmRemoval(draft, removed) && _canEdit) {
      await ref.read(widget.provider.notifier).replaceExercises(ids);
    }
  }

  Future<void> _remove(WorkoutDraft draft, WorkoutExercise exercise) async {
    if (_canEdit && await _confirmRemoval(draft, [exercise]) && _canEdit) {
      await ref
          .read(widget.provider.notifier)
          .replaceExercises(
            draft.session.exercises
                .where((item) => item.exerciseId != exercise.exerciseId)
                .map((item) => item.exerciseId),
          );
    }
  }

  Future<bool> _confirmRemoval(
    WorkoutDraft draft,
    Iterable<WorkoutExercise> removed,
  ) async {
    final populated = removed
        .where(
          (exercise) =>
              (exercise.notes?.isNotEmpty ?? false) ||
              (draft.compactInputs[exercise.exerciseId]?.weight.isNotEmpty ??
                  false) ||
              exercise.sets.length > 1 ||
              exercise.sets.any(
                (set) =>
                    (draft.inputs[set.id]?.values.any(
                          (text) => text.isNotEmpty,
                        ) ??
                        false) ||
                    set.toMap().entries.any(
                      (field) => field.key != 'id' && field.value != null,
                    ),
              ),
        )
        .toList();
    if (populated.isEmpty) return true;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Ukloniti vježbe?'),
            content: SingleChildScrollView(
              child: Text(
                'Unosi za ove vježbe bit će uklonjeni iz treninga.\n\n'
                '${populated.map((exercise) => exercise.exerciseName).join('\n')}',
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
        ) ??
        false;
  }

  Future<void> _discard(WorkoutDraft draft) async {
    if (!_canEdit) return;
    final nonempty =
        draft.session.exercises.isNotEmpty ||
        (draft.session.notes?.isNotEmpty ?? false) ||
        draft.plannedTemplate != null;
    if (nonempty) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Odustati od treninga?'),
          content: const Text(
            'Unosi ovog treninga neće biti spremljeni. Završeni treninzi ostaju sačuvani.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Nastavi trening'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Odustani od treninga'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    if (!_canEdit ||
        !identical(ref.read(workoutAccessProvider), widget.access) ||
        !identical(ref.read(widget.provider).draft, draft)) {
      return;
    }
    await ref.read(widget.provider.notifier).discard(draft);
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(widget.provider);
    final controller = ref.read(widget.provider.notifier);
    final draft = view.draft;
    final exercises = draft?.session.exercises ?? const <WorkoutExercise>[];

    if (view.loading) {
      return const Center(
        child: CircularProgressIndicator(semanticsLabel: 'Učitavanje treninga'),
      );
    }

    final access = widget.access;
    if (access != null && access.coaching == null && access.uid != null) {
      ref.watch(personalShareTargetsProvider(access));
    }
    final previous = exercises.isEmpty
        ? null
        : ref.watch(workoutReferenceHistoryProvider(widget.access));
    final ownHistory = previous == null || previous.isLoading
        ? const <WorkoutSession>[]
        : previous.asData?.value ?? const <WorkoutSession>[];
    final coachShares =
        access != null && access.coaching != null && exercises.isNotEmpty
        ? ref.watch(sharedPersonalHistoryProvider(access))
        : null;
    final history = combineSharedPersonalHistory(
      ownHistory,
      coachShares?.isLoading == true
          ? const <SharedPersonalWorkout>[]
          : coachShares?.asData?.value ?? const <SharedPersonalWorkout>[],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (view.failure != null) ...[
          _StorageMessage(view: view, controller: controller),
          const SizedBox(height: 16),
        ],
        if (view.finished) ...[
          Semantics(
            liveRegion: true,
            child: const Text('Trening je spremljen.'),
          ),
          const SizedBox(height: 12),
        ],
        if (draft != null || view.failure == null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: view.writable
                  ? draft == null
                        ? controller.start
                        : () => _pick(draft)
                  : null,
              icon: Icon(
                draft == null
                    ? Icons.play_arrow
                    : exercises.isEmpty
                    ? Icons.add
                    : Icons.edit_outlined,
              ),
              label: Text(
                draft == null
                    ? 'Započni trening'
                    : exercises.isEmpty
                    ? 'Dodaj vježbe'
                    : 'Uredi odabir vježbi',
              ),
            ),
          ),
        if (draft != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: view.writable ? () => _discard(draft) : null,
              icon: const Icon(Icons.close),
              label: const Text('Odustani od treninga'),
            ),
          ),
        if (view.failure == null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: view.writable
                  ? () async {
                      final template = await showWorkoutTemplates(
                        context,
                        widget.access,
                        canStart: draft == null,
                      );
                      if (_canEdit &&
                          template != null &&
                          ref.read(widget.provider).draft == null &&
                          identical(
                            ref.read(workoutAccessProvider),
                            widget.access,
                          )) {
                        await controller.startFromTemplate(template);
                      }
                    }
                  : null,
              icon: const Icon(Icons.list_alt),
              label: const Text('Predlošci treninga'),
            ),
          ),
        if (widget.access case final access? when access.coaching != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: view.writable
                  ? () async {
                      final assigned = await showTrainingPrograms(
                        context,
                        access,
                        canStart: draft == null,
                      );
                      if (_canEdit &&
                          assigned != null &&
                          identical(ref.read(workoutAccessProvider), access)) {
                        await controller.startFromTemplate(
                          assigned.plan,
                          assignedWorkoutId: assigned.workoutId,
                        );
                      }
                    }
                  : null,
              icon: const Icon(Icons.calendar_today),
              label: const Text('Programi treninga'),
            ),
          ),
        if (draft?.plannedTemplate case final plan?)
          Text(
            'Predložak: ${plan.name} · planirano',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        if (exercises.isEmpty && (draft != null || view.failure == null)) ...[
          const SizedBox(height: 16),
          EmptyPanel(
            icon: Destination.workout.icon,
            title: 'Tvoj prostor za trening',
            message: draft == null
                ? 'Započni novi trening kad budeš spreman.'
                : 'Odaberi vježbe za ovaj trening.',
          ),
        ],
        if (draft != null) ...[
          for (final exercise in exercises) ...[
            if (draft.plannedTemplate?.exercises
                    .where((item) => item.exerciseId == exercise.exerciseId)
                    .firstOrNull
                case final planned?)
              PlannedExerciseSummary(exercise: planned),
            WorkoutExerciseEditor(
              key: ValueKey((draft.session.id, exercise.exerciseId)),
              exercise: exercise,
              profile: EditorProfile(
                ref
                        .watch(exerciseCatalogProvider)
                        .where((entry) => entry.id == exercise.exerciseId)
                        .firstOrNull
                        ?.measurementProfile ??
                    MeasurementProfile.strength,
              ),
              previousResult: previousExerciseResult(
                exercise.exerciseId,
                history,
              ),
              draft: draft,
              view: view,
              controller: controller,
              onRemove: () => _remove(draft, exercise),
            ),
          ],
          if (previous?.hasError == true || coachShares?.hasError == true)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Prethodni rezultati trenutačno nisu dostupni.'),
            ),
          const SizedBox(height: 16),
          if (view.showValidation && !draft.canFinish) ...[
            WorkoutValidationMessage(
              exercises.isEmpty
                  ? 'Dodaj barem jednu vježbu.'
                  : 'Ispravi označene serije ili ih ukloni prije završetka.',
            ),
            const SizedBox(height: 8),
          ],
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: view.writable ? () => _finish(draft) : null,
              icon: const Icon(Icons.check),
              label: const Text('Završi trening'),
            ),
          ),
        ],
        if (view.transitioning) ...[
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: const Text('Promjena računa u tijeku…'),
          ),
        ],
        if (view.saving || view.busy) ...[
          const SizedBox(height: 8),
          Semantics(liveRegion: true, child: const Text('Spremanje…')),
        ],
      ],
    );
  }
}

class _StorageMessage extends StatelessWidget {
  const _StorageMessage({required this.view, required this.controller});

  final WorkoutView view;
  final WorkoutController controller;

  @override
  Widget build(BuildContext context) {
    final stale = view.failure == WorkoutFailure.stale;
    final message = stale
        ? 'Trening je promijenjen u drugoj kartici. Ponovno učitavanje '
              'zamijenit će nespremljene unose.'
        : view.failure == WorkoutFailure.blockedUpgrade
        ? 'Zatvori druge kartice GymLoga i pokušaj ponovno.'
        : view.failure == WorkoutFailure.outdatedStorage
        ? 'Ponovno učitaj stranicu za pristup novijoj pohrani treninga.'
        : view.draft != null
        ? 'Promjene nisu spremljene. Ostavi aplikaciju otvorenu i pokušaj ponovno.'
        : kIsWeb
        ? 'Pohrana treninga nije dostupna. Dopusti pohranu podataka za ovo '
              'web-mjesto ili otvori aplikaciju u novijem pregledniku.'
        : 'Pohrana treninga nije dostupna. Provjeri slobodan prostor i pokušaj ponovno.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WorkoutValidationMessage(message),
        TextButton(
          onPressed: view.transitioning
              ? null
              : stale
              ? controller.reload
              : controller.retry,
          child: Text(stale ? 'Ponovno učitaj trening' : 'Pokušaj ponovno'),
        ),
      ],
    );
  }
}
