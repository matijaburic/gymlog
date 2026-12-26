import 'package:material_ui/material_ui.dart';

import '../workout/workout_measurement_labels.dart';
import '../workout/exercise.dart';
import 'exercise_progress.dart';

/// Details are rendered inline in the scoped progress screen, so account
/// transitions cannot leave private data visible in a separate dialog route.
class ProgressSetDetails extends StatelessWidget {
  const ProgressSetDetails({super.key, required this.point, this.profile});

  final ExerciseProgressPoint point;
  final MeasurementProfile? profile;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (profile == null)
        Text(
          'Ukupno ponavljanja: ${point.totalRepetitionsDisplay}',
          style: Theme.of(context).textTheme.titleSmall,
        )
      else
        for (final entry in point.metrics.entries)
          Text(
            '${entry.key.label}: ${entry.value.withUnit(entry.key.unit)}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
      if (point.sets.isEmpty) const Text('Nema zapisanih serija.'),
      for (final (index, set) in point.sets.indexed)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${profile == MeasurementProfile.cardio ? 'Interval' : 'Serija'} ${index + 1}',
              ),
              Text(
                [
                  if (profile == null || set.weightKg != null)
                    measurementLabel(
                      profile == MeasurementProfile.loadedCarry
                          ? 'Ukupna težina'
                          : 'Težina',
                      set.weightKg,
                      ' kg',
                    ),
                  if (profile == null || set.repetitions != null)
                    measurementLabel('Ponavljanja', set.repetitions),
                  ...additionalMeasurementLabels(set),
                ].join(' · '),
              ),
            ],
          ),
        ),
    ],
  );
}
