import 'package:material_ui/material_ui.dart';

import 'workout_controller.dart';
import 'workout_draft.dart';
import 'workout_measurement_labels.dart';
import 'workout_session.dart';

class WorkoutValidationMessage extends StatelessWidget {
  const WorkoutValidationMessage(this.message, {super.key});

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

class WorkoutExerciseEditor extends StatefulWidget {
  const WorkoutExerciseEditor({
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
  State<WorkoutExerciseEditor> createState() => _WorkoutExerciseEditorState();
}

class _WorkoutExerciseEditorState extends State<WorkoutExerciseEditor> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final exercise = widget.exercise;
    final draft = widget.draft;
    final view = widget.view;
    final compact = draft.compactFor(exercise);
    final name = exercise.exerciseName;
    final colors = Theme.of(context).colorScheme;
    final toggle = Tooltip(
      message: _expanded ? 'Sakrij serije · $name' : 'Prikaži serije · $name',
      child: InkWell(
        onTap: () => setState(() => _expanded = !_expanded),
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  name,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              Icon(
                _expanded ? Icons.expand_less : Icons.expand_more,
                size: 18,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Card(
          color: colors.surfaceContainer,
          margin: const EdgeInsets.only(top: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_expanded && compact != null)
                  _CompactRow(
                    toggle: toggle,
                    exercise: exercise,
                    draft: draft,
                    input: compact,
                    view: view,
                    controller: widget.controller,
                  )
                else
                  Row(
                    children: [
                      Expanded(child: toggle),
                      if (_expanded)
                        IconButton(
                          tooltip: 'Ukloni vježbu $name',
                          onPressed: view.writable ? widget.onRemove : null,
                          icon: const Icon(Icons.delete_outline),
                        )
                      else
                        Text('Serije: ${exercise.sets.length}'),
                    ],
                  ),
                if (_expanded) ...[
                  if (exercise.notes case final notes? when notes.isNotEmpty)
                    Text(notes),
                  if (exercise.sets.isEmpty && view.showValidation)
                    const WorkoutValidationMessage(
                      'Dodaj barem jednu seriju za ovu vježbu.',
                    ),
                  for (final (index, set) in exercise.sets.indexed)
                    _SetEditor(
                      key: ValueKey(set.id),
                      set: set,
                      draft: draft,
                      index: index,
                      exerciseName: name,
                      writable: view.writable,
                      showValidation: view.showValidation,
                      onChanged: (field, text) => widget.controller.editSet(
                        exercise.exerciseId,
                        set.id,
                        field,
                        text,
                      ),
                      onRemove: () => widget.controller.removeSet(
                        exercise.exerciseId,
                        set.id,
                      ),
                    ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: view.writable
                          ? () => widget.controller.addSet(exercise.exerciseId)
                          : null,
                      icon: const Icon(Icons.add),
                      label: const Text('Dodaj seriju'),
                    ),
                  ),
                ] else if (compact == null &&
                    view.showValidation &&
                    exercise.sets.any((set) => draft.problemFor(set) != null))
                  const WorkoutValidationMessage(
                    'Otvori serije i ispravi označene unose.',
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactRow extends StatelessWidget {
  const _CompactRow({
    required this.toggle,
    required this.exercise,
    required this.draft,
    required this.input,
    required this.view,
    required this.controller,
  });

  final Widget toggle;
  final WorkoutExercise exercise;
  final WorkoutDraft draft;
  final CompactExerciseInput input;
  final WorkoutView view;
  final WorkoutController controller;

  @override
  Widget build(BuildContext context) {
    final name = exercise.exerciseName;
    final sets = {for (final set in exercise.sets) set.id: set};
    final repetitions = [
      for (final id in input.slots)
        if (sets[id] case final set?)
          draft.textFor(set, SetField.repetitions)
        else
          '',
    ];
    final validWeight = parseMeasurement(SetField.weight, input.weight).valid;
    final validReps = [
      for (final text in repetitions)
        parseMeasurement(SetField.repetitions, text).valid,
    ];
    final fields = [
      _CompactField(
        label: 'kg',
        accessibleLabel: 'Zajednička težina (kg) · $name',
        value: input.weight,
        valid: validWeight,
        writable: view.writable,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        action: TextInputAction.next,
        onChanged: (text) => controller.editCompact(exercise.exerciseId, text),
      ),
      for (final (index, text) in repetitions.indexed)
        _CompactField(
          label: '${index + 1}',
          accessibleLabel: 'Ponavljanja serije ${index + 1} · $name',
          value: text,
          valid: validReps[index],
          writable: view.writable,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          action: index == repetitions.length - 1
              ? TextInputAction.done
              : TextInputAction.next,
          onChanged: (text) => controller.editCompact(
            exercise.exerciseId,
            text,
            repetitionIndex: index,
          ),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final fieldWidth = constraints.maxWidth >= 480 ? 64.0 : 44.0;
            if (constraints.maxWidth >= 300 && scale <= 1.3) {
              return Row(
                children: [
                  Expanded(child: toggle),
                  for (final field in fields) ...[
                    const SizedBox(width: 4),
                    SizedBox(width: fieldWidth, child: field),
                  ],
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                toggle,
                Wrap(
                  spacing: 4,
                  runSpacing: 8,
                  children: [
                    for (final field in fields)
                      SizedBox(
                        width: scale > 1.3 ? 72 : fieldWidth,
                        child: field,
                      ),
                  ],
                ),
              ],
            );
          },
        ),
        if (!validWeight)
          const WorkoutValidationMessage(
            'Unesi valjanu težinu od nule naviše.',
          ),
        if (validReps.contains(false))
          const WorkoutValidationMessage(
            'Unesi valjan broj ponavljanja od nule naviše.',
          ),
        if (view.showValidation && exercise.sets.isEmpty)
          const WorkoutValidationMessage(
            'Unesi ponavljanja za barem jednu seriju.',
          ),
      ],
    );
  }
}

class _CompactField extends StatefulWidget {
  const _CompactField({
    required this.label,
    required this.accessibleLabel,
    required this.value,
    required this.valid,
    required this.writable,
    required this.keyboardType,
    required this.action,
    required this.onChanged,
  });

  final String label;
  final String accessibleLabel;
  final String value;
  final bool valid;
  final bool writable;
  final TextInputType keyboardType;
  final TextInputAction action;
  final ValueChanged<String> onChanged;

  @override
  State<_CompactField> createState() => _CompactFieldState();
}

class _CompactFieldState extends State<_CompactField> {
  late final _controller = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(covariant _CompactField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _controller.text) _controller.text = widget.value;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final errorBorder = widget.valid
        ? null
        : OutlineInputBorder(
            borderSide: BorderSide(color: Theme.of(context).colorScheme.error),
          );
    return Semantics(
      label: widget.accessibleLabel,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: TextField(
          controller: _controller,
          enabled: widget.writable,
          keyboardType: widget.keyboardType,
          textInputAction: widget.action,
          textAlign: TextAlign.center,
          onChanged: widget.onChanged,
          decoration: InputDecoration(
            labelText: widget.label,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            floatingLabelAlignment: FloatingLabelAlignment.center,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 14,
            ),
            border: const OutlineInputBorder(),
            enabledBorder: errorBorder,
            focusedBorder: errorBorder,
          ),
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
    final extra = additionalMeasurementLabels(widget.set);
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
          if (extra.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(extra.join(' · ')),
            ),
          if (widget.showValidation &&
              widget.draft.problemFor(widget.set) == SetProblem.blank) ...[
            const SizedBox(height: 4),
            const WorkoutValidationMessage('Unesi mjerenje ili ukloni seriju.'),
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
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
            : 'Unesi valjan broj ponavljanja od nule naviše.',
      ),
    );
  }
}
