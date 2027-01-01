import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../workout/workout_draft.dart';
import '../workout/workout_measurement_labels.dart';
import '../workout/workout_session.dart';

// Importer-generated provenance stays available but does not clutter history.
bool _sourceLine(String line) {
  final value = line.trimLeft();
  return value.startsWith('Povijesni uvoz:') || value.startsWith('Izvor:');
}

bool _sourceNote(String note) => note.split('\n').any(_sourceLine);

String? _visibleNote(String? note) {
  if (note == null || note.trim().isEmpty) return null;
  if (!_sourceNote(note)) return note;
  final visible = note
      .split('\n')
      .where((line) => !_sourceLine(line))
      .join('\n');
  return visible.trim().isEmpty ? null : visible.trim();
}

/// Read-only completed history. Never normalize or mutate a stored set.
class HistoryWorkoutSummary extends StatelessWidget {
  const HistoryWorkoutSummary({super.key, required this.session});

  final WorkoutSession session;

  @override
  Widget build(BuildContext context) {
    final notes = <({String label, String value})>[
      if (session.notes case final note?
          when note.trim().isNotEmpty && _sourceNote(note))
        (label: 'Trening', value: note),
      for (final exercise in session.exercises) ...[
        if (exercise.notes case final note?
            when note.trim().isNotEmpty && _sourceNote(note))
          (label: exercise.exerciseName, value: note),
        for (final (index, set) in exercise.sets.indexed)
          if (set.notes case final note?
              when note.trim().isNotEmpty && _sourceNote(note))
            (
              label: '${exercise.exerciseName} · serija ${index + 1}',
              value: note,
            ),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (session.linkedAuthor != null) const Text('Upisao klijent'),
        if (_visibleNote(session.notes) case final note?) Text(note),
        for (final exercise in session.exercises) ...[
          const Divider(),
          Semantics(
            header: true,
            child: Text(
              exercise.exerciseName,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (_visibleNote(exercise.notes) case final note?) Text(note),
          const SizedBox(height: 8),
          _HistoryExerciseSets(sets: exercise.sets),
        ],
        if (notes.isNotEmpty)
          ExpansionTile(
            title: const Text('Bilješke i izvorni zapis'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final note in notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('${note.label}: ${note.value}'),
                ),
            ],
          ),
      ],
    );
  }
}

class _HistoryExerciseSets extends StatelessWidget {
  const _HistoryExerciseSets({required this.sets});

  final List<WorkoutSet> sets;

  // Import provenance is folded; ordinary notes retain their existing visibility.
  List<String> _extras(WorkoutSet set) {
    final visibleNote = _visibleNote(set.notes);
    return [
      for (final label in additionalMeasurementLabels(
        set,
        includeResistanceMode:
            set.resistanceMode != ResistanceMode.externalWeight ||
            set.weightKg == null,
      ))
        if (!label.startsWith('Bilješka: '))
          label
        else if (visibleNote != null)
          'Bilješka: $visibleNote',
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (sets.isEmpty) return const Text('Nema zapisanih serija.');
    final weights = sets.map((set) => set.weightKg).toSet();
    final hasWeight = sets.any((set) => set.weightKg != null);
    final hasReps = sets.any((set) => set.repetitions != null);
    final hasDuration = sets.any((set) => set.durationSeconds != null);
    final compactReps =
        hasReps && weights.length == 1 && sets.every((s) => _extras(s).isEmpty);
    final compactDuration =
        !hasReps &&
        !hasWeight &&
        hasDuration &&
        sets.every(
          (s) => _extras(s).every((label) => label.startsWith('Trajanje: ')),
        );
    final compact = compactReps || compactDuration;
    String actual(num? value) => value == null ? '—' : formatMeasurement(value);
    String describe(WorkoutSet set) => [
      if (hasWeight) measurementLabel('Težina', set.weightKg, ' kg'),
      if (hasReps) measurementLabel('Ponavljanja', set.repetitions),
      if (hasDuration && set.durationSeconds == null)
        measurementLabel('Trajanje', null, ' s'),
      ..._extras(set),
    ].join(' · ');
    final cells = <Widget>[
      if (compactReps && hasWeight)
        _HistoryCell(
          label: 'kg',
          value: actual(weights.single),
          accessible: 'Zajednička težina: ${actual(weights.single)} kg',
        ),
      for (final (index, set) in sets.indexed)
        _HistoryCell(
          label: compact ? '${index + 1}' : 'Serija ${index + 1}',
          value: compactReps
              ? actual(set.repetitions)
              : compactDuration
              ? (set.durationSeconds == null
                    ? '—'
                    : '${actual(set.durationSeconds)} s')
              : describe(set).isEmpty
              ? 'Nema mjerenja'
              : describe(set),
          accessible:
              'Serija ${index + 1} · ${describe(set).isEmpty ? 'Nema mjerenja' : describe(set)}',
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final minimum = compact ? (scale > 1.3 ? 72 : 44) : 138;
        final fit = math.max(
          1,
          ((constraints.maxWidth + 4) / (minimum + 4)).floor(),
        );
        final columns = math.min(cells.length, math.min(compact ? 5 : 2, fit));
        final width = (constraints.maxWidth - (columns - 1) * 4) / columns;
        return Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final cell in cells) SizedBox(width: width, child: cell),
          ],
        );
      },
    );
  }
}

class _HistoryCell extends StatelessWidget {
  const _HistoryCell({
    required this.label,
    required this.value,
    required this.accessible,
  });

  final String label;
  final String value;
  final String accessible;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: accessible,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelSmall,
                  textAlign: TextAlign.center,
                ),
                Text(
                  value,
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
