import 'workout_draft.dart';
import 'workout_session.dart';

String measurementLabel(String label, num? value, [String unit = '']) =>
    '$label: ${value == null ? '—' : '${formatMeasurement(value)}$unit'}';

List<String> additionalMeasurementLabels(
  WorkoutSet set, {
  bool includeResistanceMode = true,
}) => [
  if (includeResistanceMode)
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
  if (set.restSeconds != null) measurementLabel('Odmor', set.restSeconds, ' s'),
  if (set.cadenceRpm != null)
    measurementLabel('Kadenca', set.cadenceRpm, ' o/min'),
  if (set.jumpHeightCm != null)
    measurementLabel('Visina skoka', set.jumpHeightCm, ' cm'),
  if (set.boxHeightCm != null)
    measurementLabel('Visina kutije', set.boxHeightCm, ' cm'),
  if (set.carryKettlebellCount != null)
    measurementLabel('Broj girji', set.carryKettlebellCount),
  if (set.carryLaterality case final laterality?)
    switch (laterality) {
      CarryLaterality.unilateral => 'Jednostrano nošenje',
      CarryLaterality.bilateral => 'Obostrano nošenje',
    },
  if (set.carryPosition case final position?)
    switch (position) {
      CarryPosition.sides => 'Girje uz tijelo',
      CarryPosition.overhead => 'Girje iznad glave',
    },
  if (set.notes case final notes? when notes.trim().isNotEmpty)
    'Bilješka: $notes',
  if (set.energyKcal != null)
    measurementLabel('Energija', set.energyKcal, ' kcal'),
];
