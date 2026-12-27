import 'package:material_ui/material_ui.dart';

import 'workout_draft.dart';
import 'workout_measurement_labels.dart';
import 'workout_session.dart';

typedef PreviousExerciseResult = ({
  DateTime completedAt,
  List<WorkoutSet> sets,
});

/// The repository already orders completed history newest first, with a
/// deterministic ID tie-breaker. Do not skip a most recent occurrence with
/// missing measurements or fall back to another exercise variation.
PreviousExerciseResult? previousExerciseResult(
  String exerciseId,
  List<WorkoutSession> history,
) {
  for (final session in history) {
    final completed = session.completedAt;
    if (completed == null) continue;
    final entries = session.exercises.where((e) => e.exerciseId == exerciseId);
    if (entries.isEmpty) continue;
    return (
      completedAt: completed,
      sets: List.unmodifiable(entries.expand((e) => e.sets)),
    );
  }
  return null;
}

String previousSetLabel(WorkoutSet set) {
  final weight = set.weightKg;
  final reps = set.repetitions;
  final primary = [
    if (weight != null) '${formatMeasurement(weight)} kg',
    if (reps != null) '${formatMeasurement(reps)} pon.',
  ].join(' × ');
  final details = [
    if (primary.isNotEmpty) primary,
    ...additionalMeasurementLabels(
      set,
      includeResistanceMode:
          set.resistanceMode != ResistanceMode.externalWeight || weight == null,
    ),
  ];
  return details.isEmpty ? 'Nema mjerenja' : details.join(' · ');
}

/// Read-only and independent of the current draft. Wrap each historical set
/// separately, keeping all sets (not just the four compact input slots).
class PreviousExerciseResultPanel extends StatelessWidget {
  const PreviousExerciseResultPanel({super.key, required this.result});

  final PreviousExerciseResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = MaterialLocalizations.of(context)
        .formatCompactDate(result.completedAt.toLocal());
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 12),
          Text(
            'Prošli trening · $date',
            style: style?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (result.sets.isEmpty)
            Text('Nema zapisanih serija.', style: style)
          else
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final (index, set) in result.sets.indexed)
                  Text('${index + 1}. ${previousSetLabel(set)}', style: style),
              ],
            ),
        ],
      ),
    );
  }
}
