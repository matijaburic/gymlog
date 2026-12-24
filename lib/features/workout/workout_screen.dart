import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/destination.dart';
import '../../shared/empty_panel.dart';
import 'exercise_catalog.dart';
import 'exercise_picker.dart';
import 'workout_controller.dart';
import 'workout_draft.dart';
import 'workout_session.dart';

class WorkoutScreen extends ConsumerStatefulWidget {
  const WorkoutScreen({super.key});

  @override
  ConsumerState<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends ConsumerState<WorkoutScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(workoutProvider.notifier).refreshOnEntry();
    });
  }

  Future<void> _pick(WorkoutDraft draft) async {
    final exercises = draft.session.exercises;
    final selected = await showExercisePicker(
      context,
      catalog: ref.read(exerciseCatalogProvider),
      selected: exercises,
    );
    if (!mounted || selected == null) return;
    final ids = selected.map((exercise) => exercise.exerciseId).toSet();
    final removed = exercises.where((item) => !ids.contains(item.exerciseId));
    if (await _confirmRemoval(draft, removed) && mounted) {
      await ref.read(workoutProvider.notifier).replaceExercises(ids);
    }
  }

  Future<void> _remove(WorkoutDraft draft, WorkoutExercise exercise) async {
    if (await _confirmRemoval(draft, [exercise]) && mounted) {
      await ref
          .read(workoutProvider.notifier)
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

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(workoutProvider);
    final controller = ref.read(workoutProvider.notifier);
    final draft = view.draft;
    final exercises = draft?.session.exercises ?? const <WorkoutExercise>[];

    if (view.loading) {
      return const Center(
        child: CircularProgressIndicator(semanticsLabel: 'Učitavanje treninga'),
      );
    }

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
        if (view.saving || view.busy) ...[
          const SizedBox(height: 8),
          Semantics(liveRegion: true, child: const Text('Spremanje…')),
        ],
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
          for (final exercise in exercises)
            _ExerciseEditor(
              key: ValueKey((draft.session.id, exercise.exerciseId)),
              exercise: exercise,
              draft: draft,
              view: view,
              controller: controller,
              onRemove: () => _remove(draft, exercise),
            ),
          const SizedBox(height: 16),
          if (view.showValidation && !draft.canFinish) ...[
            _ValidationMessage(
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
              onPressed: view.writable ? controller.finish : null,
              icon: const Icon(Icons.check),
              label: const Text('Završi trening'),
            ),
          ),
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
        : view.draft != null
        ? 'Promjene nisu spremljene. Ostavi aplikaciju otvorenu i pokušaj ponovno.'
        : kIsWeb
        ? 'Pohrana treninga nije dostupna. Dopusti pohranu podataka za ovo '
              'web-mjesto ili otvori aplikaciju u novijem pregledniku.'
        : 'Pohrana treninga nije dostupna. Provjeri slobodan prostor i pokušaj ponovno.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ValidationMessage(message),
        TextButton(
          onPressed: stale ? controller.reload : controller.retry,
          child: Text(stale ? 'Ponovno učitaj trening' : 'Pokušaj ponovno'),
        ),
      ],
    );
  }
}

class _ValidationMessage extends StatelessWidget {
  const _ValidationMessage(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}

class _ExerciseEditor extends StatelessWidget {
  const _ExerciseEditor({
    super.key,
    required this.exercise,
    required this.draft,
    required this.view,
    required this.controller,
    required this.onRemove,
  });

  final WorkoutExercise exercise;
  final WorkoutDraft draft;
  final WorkoutView view;
  final WorkoutController controller;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.surfaceContainer,
      margin: const EdgeInsets.only(top: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              contentPadding: const EdgeInsets.only(left: 4),
              leading: Icon(Destination.workout.icon, color: colors.primary),
              title: Semantics(
                header: true,
                child: Text(exercise.exerciseName),
              ),
              trailing: IconButton(
                tooltip: 'Ukloni vježbu ${exercise.exerciseName}',
                onPressed: view.writable ? onRemove : null,
                icon: const Icon(Icons.delete_outline),
              ),
            ),
            if (exercise.sets.isEmpty)
              const _ValidationMessage(
                'Dodaj barem jednu seriju za ovu vježbu.',
              ),
            for (final (index, set) in exercise.sets.indexed)
              _SetEditor(
                key: ValueKey(set.id),
                set: set,
                draft: draft,
                index: index,
                exerciseName: exercise.exerciseName,
                writable: view.writable,
                showValidation: view.showValidation,
                onChanged: (field, text) => controller.editSet(
                  exercise.exerciseId,
                  set.id,
                  field,
                  text,
                ),
                onRemove: () =>
                    controller.removeSet(exercise.exerciseId, set.id),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: view.writable
                    ? () => controller.addSet(exercise.exerciseId)
                    : null,
                icon: const Icon(Icons.add),
                label: const Text('Dodaj seriju'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SetEditor extends StatefulWidget {
  const _SetEditor({
    super.key,
    required this.set,
    required this.draft,
    required this.index,
    required this.exerciseName,
    required this.writable,
    required this.showValidation,
    required this.onChanged,
    required this.onRemove,
  });

  final WorkoutSet set;
  final WorkoutDraft draft;
  final int index;
  final String exerciseName;
  final bool writable;
  final bool showValidation;
  final void Function(SetField, String) onChanged;
  final VoidCallback onRemove;

  @override
  State<_SetEditor> createState() => _SetEditorState();
}

class _SetEditorState extends State<_SetEditor> {
  late final _controllers = {
    for (final field in SetField.values)
      field: TextEditingController(
        text: widget.draft.textFor(widget.set, field),
      ),
  };

  @override
  void didUpdateWidget(covariant _SetEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    for (final field in SetField.values) {
      final controller = _controllers[field]!;
      final text = widget.draft.textFor(widget.set, field);
      if (controller.text != text) controller.text = text;
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final number = widget.index + 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Serija $number')),
              IconButton(
                tooltip: 'Ukloni seriju $number · ${widget.exerciseName}',
                onPressed: widget.writable ? widget.onRemove : null,
                icon: const Icon(Icons.remove_circle_outline),
              ),
            ],
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final weight = _field(SetField.weight);
              final reps = _field(SetField.repetitions);
              if (constraints.maxWidth < 270 ||
                  MediaQuery.textScalerOf(context).scale(14) > 21) {
                return Column(
                  children: [weight, const SizedBox(height: 8), reps],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: weight),
                  const SizedBox(width: 8),
                  Expanded(child: reps),
                ],
              );
            },
          ),
          if (widget.showValidation &&
              widget.draft.problemFor(widget.set) == SetProblem.blank) ...[
            const SizedBox(height: 4),
            const _ValidationMessage('Unesi mjerenje ili ukloni seriju.'),
          ],
        ],
      ),
    );
  }

  Widget _field(SetField field) {
    final controller = _controllers[field]!;
    final weight = field == SetField.weight;
    final valid = parseMeasurement(field, controller.text).valid;
    return TextField(
      controller: controller,
      enabled: widget.writable,
      keyboardType: TextInputType.numberWithOptions(decimal: weight),
      textInputAction: weight ? TextInputAction.next : TextInputAction.done,
      onChanged: (text) => widget.onChanged(field, text),
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: weight ? 'Težina (kg)' : 'Ponavljanja',
        errorMaxLines: 3,
        errorText: valid
            ? null
            : weight
            ? 'Unesi valjan broj od nule naviše.'
            : 'Unesi cijeli broj od nule naviše.',
      ),
    );
  }
}
