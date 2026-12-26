import 'package:material_ui/material_ui.dart';

import '../workout/workout_measurement_labels.dart';
import 'exercise_progress.dart';

/// Details are rendered inline in the scoped progress screen, so account
/// transitions cannot leave private data visible in a separate dialog route.
class ProgressSetDetails extends StatelessWidget {
  const ProgressSetDetails({super.key, required this.point});

  final ExerciseProgressPoint point;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Ukupno ponavljanja: ${point.totalRepetitionsLabel ?? '—'}',
        style: Theme.of(context).textTheme.titleSmall,
      ),
      if (point.sets.isEmpty) const Text('Nema zapisanih serija.'),
      for (final (index, set) in point.sets.indexed)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Serija ${index + 1}'),
              Text(
                [
                  measurementLabel('Težina', set.weightKg, ' kg'),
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
