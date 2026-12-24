import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/destination.dart';
import '../../shared/empty_panel.dart';
import 'exercise_catalog.dart';
import 'exercise_picker.dart';
import 'workout_session.dart';

final _workoutDraftProvider =
    NotifierProvider<_WorkoutDraft, List<WorkoutExercise>>(_WorkoutDraft.new);

class _WorkoutDraft extends Notifier<List<WorkoutExercise>> {
  @override
  List<WorkoutExercise> build() => const [];

  void replaceExercises(List<WorkoutExercise> exercises) {
    state = List.unmodifiable(exercises);
  }
}

class WorkoutScreen extends ConsumerWidget {
  const WorkoutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exercises = ref.watch(_workoutDraftProvider);
    final colors = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () async {
              final selected = await showExercisePicker(
                context,
                catalog: ref.read(exerciseCatalogProvider),
                selected: exercises,
              );
              if (context.mounted && selected != null) {
                ref
                    .read(_workoutDraftProvider.notifier)
                    .replaceExercises(selected);
              }
            },
            icon: Icon(exercises.isEmpty ? Icons.add : Icons.edit_outlined),
            label: Text(
              exercises.isEmpty ? 'Dodaj vježbe' : 'Uredi odabir vježbi',
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (exercises.isEmpty)
          EmptyPanel(
            icon: Destination.workout.icon,
            title: 'Tvoj prostor za trening',
            message: 'Odaberi vježbe za ovaj trening.',
          )
        else
          Card(
            color: colors.surfaceContainer,
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(26),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [
                  for (final exercise in exercises)
                    ListTile(
                      key: ValueKey(exercise.exerciseId),
                      leading: Icon(
                        Destination.workout.icon,
                        color: colors.primary,
                      ),
                      title: Text(exercise.exerciseName),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
