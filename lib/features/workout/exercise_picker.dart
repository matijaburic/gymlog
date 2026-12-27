import 'package:material_ui/material_ui.dart';

import 'exercise.dart';
import 'exercise_catalog.dart';
import 'workout_session.dart';

Future<List<WorkoutExercise>?> showExercisePicker(
  BuildContext context, {
  required List<Exercise> catalog,
  required List<WorkoutExercise> selected,
  Widget Function(WidgetBuilder builder)? routeGuard,
}) => showDialog<List<WorkoutExercise>>(
  context: context,
  builder: (context) {
    Widget buildPicker(BuildContext context) {
      final picker = _ExercisePicker(catalog: catalog, selected: selected);
      if (MediaQuery.sizeOf(context).width < 640) {
        return Dialog.fullscreen(child: picker);
      }
      return Dialog(
        clipBehavior: Clip.antiAlias,
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 740),
        child: picker,
      );
    }

    return routeGuard?.call(buildPicker) ?? buildPicker(context);
  },
);

class _ExercisePicker extends StatefulWidget {
  const _ExercisePicker({required this.catalog, required this.selected});

  final List<Exercise> catalog;
  final List<WorkoutExercise> selected;

  @override
  State<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends State<_ExercisePicker> {
  final _search = TextEditingController();
  late final _selected = {
    for (final exercise in widget.selected) exercise.exerciseId: exercise,
  };
  MuscleGroup? _muscleGroup;
  ExerciseType? _type;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final exercises = findExercises(
      selectableWorkoutExercises(widget.catalog),
      query: _search.text,
      muscleGroup: _muscleGroup,
      type: _type,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Odaberi vježbe',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Zatvori odabir',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Pretraži vježbe',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Očisti pretragu',
                      onPressed: () => setState(_search.clear),
                      icon: const Icon(Icons.clear),
                    ),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _PickerFilter(
                  allLabel: 'Sve skupine',
                  value: _muscleGroup,
                  values: MuscleGroup.values,
                  labelOf: (group) => group.label,
                  onChanged: (group) => setState(() => _muscleGroup = group),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _PickerFilter(
                  allLabel: 'Sve vrste',
                  value: _type,
                  values: ExerciseType.values,
                  labelOf: (type) => type.label,
                  onChanged: (type) => setState(() => _type = type),
                ),
              ),
            ],
          ),
          const Divider(height: 12),
          Expanded(
            child: exercises.isEmpty
                ? const Center(
                    child: Text(
                      'Nema vježbi za ovaj odabir.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView.builder(
                    key: ValueKey((_search.text, _muscleGroup, _type)),
                    itemCount: exercises.length,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemBuilder: (context, index) {
                      final exercise = exercises[index];
                      final selected = _selected.containsKey(exercise.id);
                      return CheckboxListTile(
                        key: ValueKey(exercise.id),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                        ),
                        selected: selected,
                        value: selected,
                        title: Text(exercise.name),
                        subtitle: Text(
                          '${exercise.muscleGroup.label} · ${exercise.type.label}',
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                        onChanged: (checked) {
                          setState(() {
                            if (checked == true) {
                              _selected[exercise.id] =
                                  widget.selected
                                      .where(
                                        (entry) =>
                                            entry.exerciseId == exercise.id,
                                      )
                                      .firstOrNull ??
                                  WorkoutExercise(
                                    exerciseId: exercise.id,
                                    exerciseName: exercise.name,
                                  );
                            } else {
                              _selected.remove(exercise.id);
                            }
                          });
                        },
                      );
                    },
                  ),
          ),
          const Divider(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () =>
                Navigator.of(context).pop(_selected.values.toList()),
            child: Text('Potvrdi odabir (${_selected.length})'),
          ),
        ],
      ),
    );
  }
}

class _PickerFilter<T> extends StatelessWidget {
  const _PickerFilter({
    required this.allLabel,
    required this.value,
    required this.values,
    required this.labelOf,
    required this.onChanged,
  });

  final String allLabel;
  final T? value;
  final List<T> values;
  final String Function(T) labelOf;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            isExpanded: true,
            menuMaxHeight: 320,
            value: value,
            items: [
              DropdownMenuItem<T>(child: _filterLabel(allLabel)),
              for (final option in values)
                DropdownMenuItem<T>(
                  value: option,
                  child: _filterLabel(labelOf(option)),
                ),
            ],
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }

  Widget _filterLabel(String label) =>
      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
}
