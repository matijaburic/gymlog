import 'workout_draft.dart';
import 'workout_session.dart';

String measurementLabel(String label, num? value, [String unit = '']) =>
    '$label: ${value == null ? '—' : '${formatMeasurement(value)}$unit'}';

List<String> additionalMeasurementLabels(WorkoutSet set) => [
  if (set.resistanceMode case final mode?)
    switch (mode) {
      ResistanceMode.externalWeight => 'Vanjsko opterećenje',
      ResistanceMode.bodyweight => 'Vlastita težina',
      ResistanceMode.assisted => 'Potpomognuto',
      ResistanceMode.band => 'Elastična traka',
    },
  if (set.assistanceKg != null)
    measurementLabel('Pomoć', set.assistanceKg, ' kg'),
  if (set.resistanceBand case final band? when band.isNotEmpty) 'Traka: $band',
  if (set.durationSeconds != null)
    measurementLabel('Trajanje', set.durationSeconds, ' s'),
  if (set.distanceMeters != null)
    measurementLabel('Udaljenost', set.distanceMeters, ' m'),
  if (set.speedKmh != null) measurementLabel('Brzina', set.speedKmh, ' km/h'),
  if (set.averageHeartRateBpm != null)
    measurementLabel('Prosječni puls', set.averageHeartRateBpm, ' otk./min'),
  if (set.energyKcal != null)
    measurementLabel('Energija', set.energyKcal, ' kcal'),
];
