import 'package:material_ui/material_ui.dart';

import 'editor_profile.dart';
import 'workout_controller.dart';
import 'workout_draft.dart';
import 'workout_measurement_labels.dart';
import 'workout_session.dart';
import 'workout_previous_result.dart';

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
    required this.profile,
    required this.draft,
    required this.view,
    required this.controller,
    required this.onRemove,
    this.previousResult,
    this.showCompletion = true,
  });

  final WorkoutExercise exercise;
  final EditorProfile profile;
  final WorkoutDraft draft;
  final WorkoutView view;
  final WorkoutController controller;
  final VoidCallback? onRemove;
  final PreviousExerciseResult? previousResult;
  final bool showCompletion;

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
    final profile = widget.profile;
    final compact = draft.compactFor(
      exercise,
      primary: profile.primary,
      sharedWeight: profile.sharedWeight,
    );
    final retained =
        compact == null && (profile.primary.seconds || profile.bodyweight)
        ? draft.retainedPrimarySlots(exercise, profile.primary)
        : null;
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: Theme.of(context).textTheme.titleSmall),
                    if (profile.primary.seconds && !_expanded)
                      Text(
                        'Trajanje (s)',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                  ],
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
    final completedCount = exercise.sets.where(draft.isSetCompleted).length;
    final eligible = exercise.sets.any((set) => draft.problemFor(set) == null);
    final completionValue = completedCount == 0
        ? false
        : completedCount == exercise.sets.length
        ? true
        : null;
    final header = Row(
      children: [
        Expanded(child: toggle),
        if (widget.showCompletion) ...[
          Text(
            '$completedCount/${exercise.sets.length}',
            style: Theme.of(context).textTheme.labelSmall,
          ),
          _CompletionCheck(
            label: 'Označi cijelu vježbu · $name',
            value: completionValue,
            tristate: true,
            onChanged: view.writable && eligible
                ? () => widget.controller.toggleExerciseCompletion(
                    exercise.exerciseId,
                  )
                : null,
          ),
        ],
      ],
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
                if (!_expanded && (compact != null || retained != null))
                  _CompactRow(
                    toggle: header,
                    exercise: exercise,
                    profile: profile,
                    draft: draft,
                    input: compact ?? retained!,
                    retained: retained != null,
                    view: view,
                    controller: widget.controller,
                    showCompletion: widget.showCompletion,
                  )
                else
                  Row(
                    children: [
                      Expanded(child: header),
                      if (_expanded && widget.onRemove != null)
                        IconButton(
                          tooltip: 'Ukloni vježbu $name',
                          onPressed: view.writable ? widget.onRemove : null,
                          icon: const Icon(Icons.delete_outline),
                        )
                      else if (!widget.showCompletion)
                        Text('Serije: ${exercise.sets.length}'),
                    ],
                  ),
                if (_expanded) ...[
                  if (profile.carry)
                    const Text(
                      'Težina je ukupna težina svih girji, ne težina jedne girje.',
                    ),
                  if (profile.primary.seconds)
                    const Text('Trajanje: sekunde ili min:sek (npr. 1:15).'),
                  if (exercise.sets.isEmpty &&
                      compact == null &&
                      (draft
                              .compactInputs[exercise.exerciseId]
                              ?.weight
                              .isNotEmpty ??
                          false))
                    Text(
                      'Prethodni nedovršeni unos težine: ${draft.compactInputs[exercise.exerciseId]!.weight} kg. Dodavanje serije ga čuva.',
                    ),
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
                      profile: profile,
                      draft: draft,
                      index: index,
                      exerciseName: name,
                      writable: view.writable,
                      showValidation: view.showValidation,
                      showCompletion: widget.showCompletion,
                      onToggleCompletion: () => widget.controller
                          .toggleSetCompletion(exercise.exerciseId, set.id),
                      onChanged: (field, text) => widget.controller.editSet(
                        exercise.exerciseId,
                        set.id,
                        field,
                        text,
                      ),
                      onMetadata: (key, value) =>
                          widget.controller.editSetMetadata(
                            exercise.exerciseId,
                            set.id,
                            key,
                            value,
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
                if (!_expanded && profile.bodyweight)
                  _BodyweightResistanceSummary(
                    exercise: exercise,
                    draft: draft,
                    onOpenDetails: () => setState(() => _expanded = true),
                    slots: (compact ?? retained)?.slots,
                  ),
                if (widget.previousResult case final previous?)
                  PreviousExerciseResultPanel(result: previous),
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
    required this.profile,
    required this.draft,
    required this.input,
    required this.retained,
    required this.view,
    required this.controller,
    required this.showCompletion,
  });

  final Widget toggle;
  final WorkoutExercise exercise;
  final EditorProfile profile;
  final WorkoutDraft draft;
  final CompactExerciseInput input;
  final bool retained;
  final WorkoutView view;
  final WorkoutController controller;
  final bool showCompletion;

  @override
  Widget build(BuildContext context) {
    final name = exercise.exerciseName;
    final sets = {for (final set in exercise.sets) set.id: set};
    final repetitions = [
      for (final id in input.slots)
        if (sets[id] case final set?)
          draft.textFor(set, profile.primary)
        else
          '',
    ];
    final validWeight = parseMeasurement(SetField.weight, input.weight).valid;
    final validReps = [
      for (final text in repetitions)
        parseMeasurement(profile.primary, text).valid,
    ];
    Widget withCheck(Widget field, int? index) {
      if (!showCompletion) return field;
      if (index == null) {
        return Column(children: [field, const SizedBox(height: 48)]);
      }
      final set = sets[input.slots[index]];
      return Column(
        children: [
          field,
          _CompletionCheck(
            label: 'Označi seriju ${index + 1} · $name',
            value: set != null && draft.isSetCompleted(set),
            onChanged:
                view.writable && set != null && draft.problemFor(set) == null
                ? () => controller.toggleSetCompletion(
                    exercise.exerciseId,
                    set.id,
                  )
                : null,
          ),
        ],
      );
    }

    final fields = <Widget>[
      if (profile.sharedWeight && !retained)
        withCheck(
          _CompactField(
            label: 'kg',
            accessibleLabel: profile.carry
                ? 'Ukupna težina (kg) · $name'
                : 'Zajednička težina (kg) · $name',
            value: input.weight,
            valid: validWeight,
            writable: view.writable,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            action: TextInputAction.next,
            onChanged: (text) => controller.editCompact(
              exercise.exerciseId,
              text,
              primary: profile.primary,
              sharedWeight: profile.sharedWeight,
            ),
          ),
          null,
        ),
      for (final (index, text) in repetitions.indexed)
        withCheck(
          _CompactField(
            label: '${index + 1}',
            accessibleLabel: profile.primary.seconds
                ? 'Trajanje serije ${index + 1} (s) · $name'
                : 'Ponavljanja serije ${index + 1} · $name',
            value: text,
            valid: validReps[index],
            writable: view.writable,
            keyboardType: profile.primary.seconds
                ? TextInputType.datetime
                : const TextInputType.numberWithOptions(decimal: true),
            action: index == repetitions.length - 1
                ? TextInputAction.done
                : TextInputAction.next,
            onChanged: (text) {
              if (retained) {
                controller.editRetainedPrimary(
                  exercise.exerciseId,
                  index,
                  text,
                  profile.primary,
                );
              } else {
                controller.editCompact(
                  exercise.exerciseId,
                  text,
                  repetitionIndex: index,
                  primary: profile.primary,
                  sharedWeight: profile.sharedWeight,
                );
              }
            },
          ),
          index,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        toggle,
        LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final fieldWidth = constraints.maxWidth >= 480 ? 64.0 : 44.0;
            if (scale <= 1.3 &&
                constraints.maxWidth >=
                    fields.length * 44 + (fields.length - 1) * 4) {
              return Row(
                children: [
                  for (final (index, field) in fields.indexed) ...[
                    if (index > 0) const SizedBox(width: 4),
                    Expanded(child: field),
                  ],
                ],
              );
            }
            return Wrap(
              spacing: 4,
              runSpacing: 8,
              children: [
                for (final field in fields)
                  SizedBox(width: scale > 1.3 ? 72 : fieldWidth, child: field),
              ],
            );
          },
        ),
        if (retained && !profile.bodyweight)
          Text(
            'Ostali podaci u detaljima serija.',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        if (!validWeight && !retained)
          const WorkoutValidationMessage(
            'Unesi valjanu težinu od nule naviše.',
          ),
        if (validReps.contains(false))
          WorkoutValidationMessage(
            profile.primary.seconds
                ? 'Unesi trajanje u sekundama ili min:sek.'
                : 'Unesi valjan broj ponavljanja od nule naviše.',
          ),
        if (view.showValidation && exercise.sets.isEmpty)
          WorkoutValidationMessage(
            profile.primary.seconds
                ? 'Unesi trajanje za barem jednu seriju.'
                : 'Unesi ponavljanja za barem jednu seriju.',
          ),
      ],
    );
  }
}

/// Uses the Material checkbox's semantics and a full-height compact target.
class _CompletionCheck extends StatelessWidget {
  const _CompletionCheck({
    required this.label,
    required this.value,
    this.tristate = false,
    this.onChanged,
  });

  final String label;
  final bool? value;
  final bool tristate;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: Semantics(
      label: label,
      child: SizedBox(
        height: 48,
        child: Checkbox(
          key: ValueKey(('completion', label)),
          value: value,
          tristate: tristate,
          onChanged: onChanged == null ? null : (_) => onChanged!(),
        ),
      ),
    ),
  );
}

/// Keep the resistance associated with its actual set even when four
/// repetition slots cannot represent every extra measurement. No mode or
/// weight is inferred for historical entries with missing metadata.
class _BodyweightResistanceSummary extends StatelessWidget {
  const _BodyweightResistanceSummary({
    required this.exercise,
    required this.draft,
    required this.onOpenDetails,
    required this.slots,
  });

  final WorkoutExercise exercise;
  final WorkoutDraft draft;
  final VoidCallback onOpenDetails;
  final List<String?>? slots;
  bool get showRepetitions => slots == null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final hasResistance = exercise.sets.any(
      (set) =>
          set.resistanceMode != null ||
          set.resistanceBand != null ||
          draft.textFor(set, SetField.weight).isNotEmpty ||
          draft.textFor(set, SetField.assistance).isNotEmpty,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          onPressed: onOpenDetails,
          icon: const Icon(Icons.tune, size: 18),
          label: const Text('Vrsta otpora'),
        ),
        if (hasResistance || showRepetitions)
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (final (index, set) in exercise.sets.indexed)
                Text(
                  '${(slots?.indexOf(set.id) ?? index) + 1}. ${_setLabel(set)}',
                  style: style,
                ),
            ],
          )
        else
          Text('Otpor nije zabilježen.', style: style),
      ],
    );
  }

  String _setLabel(WorkoutSet set) {
    final weight = draft.textFor(set, SetField.weight);
    final assistance = draft.textFor(set, SetField.assistance);
    final reps = draft.textFor(set, SetField.repetitions);
    final mode = switch (set.resistanceMode) {
      ResistanceMode.bodyweight => 'Vlastita težina',
      ResistanceMode.assisted => 'Potpomognuto',
      ResistanceMode.band =>
        set.resistanceBand?.trim().isNotEmpty == true
            ? 'Traka: ${set.resistanceBand}'
            : 'Traka',
      ResistanceMode.externalWeight => 'Dodatna težina',
      null => 'Otpor nije zabilježen',
    };
    return [
      if (showRepetitions) reps.isEmpty ? '— pon.' : '$reps pon.',
      mode,
      if (set.resistanceMode != ResistanceMode.band)
        if (set.resistanceBand case final band? when band.trim().isNotEmpty)
          'Traka: $band',
      if (weight.isNotEmpty) '$weight kg',
      if (assistance.isNotEmpty) 'Pomoć: $assistance kg',
    ].join(' · ');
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
    required this.profile,
    required this.draft,
    required this.index,
    required this.exerciseName,
    required this.writable,
    required this.showValidation,
    required this.onChanged,
    required this.onMetadata,
    required this.onRemove,
    required this.showCompletion,
    required this.onToggleCompletion,
  });

  final WorkoutSet set;
  final EditorProfile profile;
  final WorkoutDraft draft;
  final int index;
  final String exerciseName;
  final bool writable;
  final bool showValidation;
  final void Function(SetField, String) onChanged;
  final void Function(String, String?) onMetadata;
  final VoidCallback? onRemove;
  final bool showCompletion;
  final VoidCallback onToggleCompletion;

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
    final profile = widget.profile;
    final retained = {...widget.set.toMap()};
    for (final field in profile.fields) {
      retained[field.key] = null;
    }
    if (profile.carry) {
      for (final field in [
        'carryKettlebellCount',
        'carryLaterality',
        'carryPosition',
      ]) {
        retained[field] = null;
      }
    }
    if (profile.bodyweight) {
      retained['resistanceBand'] = null;
      retained['resistanceMode'] = null;
    }
    if (profile.supportsNotes) retained['notes'] = null;
    final extra = [
      if (!profile.fields.contains(SetField.weight) &&
          widget.set.weightKg != null)
        measurementLabel(
          'Ranije unesena težina (zadržana)',
          widget.set.weightKg,
          ' kg',
        ),
      if (!profile.fields.contains(SetField.repetitions) &&
          widget.set.repetitions != null)
        measurementLabel(
          'Ranije unesena ponavljanja (zadržana)',
          widget.set.repetitions,
        ),
      ...additionalMeasurementLabels(WorkoutSet.fromMap(retained)),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Serija $number')),
              if (widget.showCompletion)
                _CompletionCheck(
                  label: 'Označi seriju $number · ${widget.exerciseName}',
                  value: widget.draft.isSetCompleted(widget.set),
                  onChanged:
                      widget.writable &&
                          widget.draft.problemFor(widget.set) == null
                      ? widget.onToggleCompletion
                      : null,
                ),
              IconButton(
                tooltip: 'Ukloni seriju $number · ${widget.exerciseName}',
                onPressed: widget.writable ? widget.onRemove : null,
                icon: const Icon(Icons.remove_circle_outline),
              ),
            ],
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow =
                  constraints.maxWidth < 270 ||
                  MediaQuery.textScalerOf(context).scale(14) > 21;
              final width = narrow
                  ? constraints.maxWidth
                  : (constraints.maxWidth - 8) / 2;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final field in profile.fields)
                    SizedBox(width: width, child: _field(field)),
                  if (profile.bodyweight) ...[
                    SizedBox(
                      width: width,
                      child: _choice(
                        'resistanceMode',
                        'Vrsta otpora',
                        widget.set.resistanceMode?.name,
                        const {
                          'bodyweight': 'Vlastita težina',
                          'assisted': 'Potpomognuto',
                          'band': 'Traka',
                          'externalWeight': 'Dodatna težina',
                        },
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _text(
                        'resistanceBand',
                        'Elastična traka',
                        widget.set.resistanceBand,
                        200,
                      ),
                    ),
                  ],
                  if (profile.carry) ...[
                    SizedBox(
                      width: width,
                      child: _choice(
                        'carryKettlebellCount',
                        'Broj girji',
                        widget.set.carryKettlebellCount?.toString(),
                        const {'1': 'Jedna', '2': 'Dvije'},
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _choice(
                        'carryLaterality',
                        'Strana',
                        widget.set.carryLaterality?.name,
                        const {
                          'unilateral': 'Jednostrano',
                          'bilateral': 'Obostrano',
                        },
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _choice(
                        'carryPosition',
                        'Položaj',
                        widget.set.carryPosition?.name,
                        const {'sides': 'Uz tijelo', 'overhead': 'Iznad glave'},
                      ),
                    ),
                  ],
                  if (profile.supportsNotes)
                    SizedBox(
                      width: constraints.maxWidth,
                      child: _text('notes', 'Bilješka', widget.set.notes, 4096),
                    ),
                ],
              );
            },
          ),
          for (final field in SetField.values)
            if (!profile.fields.contains(field) &&
                !parseMeasurement(
                  field,
                  widget.draft.textFor(widget.set, field),
                ).valid)
              Row(
                children: [
                  const Expanded(
                    child: WorkoutValidationMessage(
                      'Neispravan nedovršeni unos iz starije verzije.',
                    ),
                  ),
                  TextButton(
                    onPressed: widget.writable
                        ? () => widget.onChanged(field, '')
                        : null,
                    child: const Text('Očisti unos'),
                  ),
                ],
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

  Widget _choice(
    String key,
    String label,
    String? value,
    Map<String, String> options,
  ) => DropdownButtonFormField<String>(
    key: ValueKey("${widget.set.id}-$key"),
    initialValue: value ?? '',
    isExpanded: true,
    decoration: InputDecoration(
      border: const OutlineInputBorder(),
      labelText: label,
    ),
    items: [
      const DropdownMenuItem(value: '', child: Text('Nepoznato')),
      for (final entry in options.entries)
        DropdownMenuItem(value: entry.key, child: Text(entry.value)),
    ],
    onChanged: widget.writable
        ? (value) => widget.onMetadata(key, value)
        : null,
  );

  Widget _text(String key, String label, String? value, int maxLength) =>
      TextFormField(
        key: ValueKey((widget.set.id, key)),
        initialValue: value ?? '',
        enabled: widget.writable,
        maxLength: maxLength,
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          labelText: label,
          counterText: '',
        ),
        onChanged: (value) => widget.onMetadata(key, value),
      );

  Widget _field(SetField field) {
    final controller = _controllers[field]!;
    final valid = parseMeasurement(field, controller.text).valid;
    final label = switch (field) {
      SetField.weight =>
        widget.profile.carry
            ? 'Ukupna težina (kg)'
            : widget.profile.bodyweight
            ? 'Dodatna težina (kg)'
            : 'Težina (kg)',
      SetField.repetitions => 'Ponavljanja',
      SetField.duration => 'Trajanje (s ili min:sek)',
      SetField.distance => 'Udaljenost (m)',
      SetField.speed => 'Brzina (km/h)',
      SetField.assistance => 'Pomoć (kg)',
      SetField.rest => 'Odmor (s ili min:sek)',
      SetField.cadence => 'Kadenca (RPM)',
      SetField.jumpHeight => 'Visina skoka (cm)',
      SetField.boxHeight => 'Visina kutije (cm)',
    };
    return TextField(
      controller: controller,
      enabled: widget.writable,
      keyboardType: field.seconds
          ? TextInputType.datetime
          : const TextInputType.numberWithOptions(decimal: true),
      textInputAction: field == widget.profile.fields.last
          ? TextInputAction.done
          : TextInputAction.next,
      onChanged: (text) => widget.onChanged(field, text),
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
        errorMaxLines: 3,
        errorText: valid
            ? null
            : field.seconds
            ? 'Unesi sekunde ili min:sek.'
            : field == SetField.repetitions
            ? 'Unesi valjan broj ponavljanja od nule naviše.'
            : 'Unesi valjan broj od nule naviše.',
      ),
    );
  }
}
