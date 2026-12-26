import '../workout/exercise.dart';
import '../workout/workout_draft.dart';
import '../workout/workout_session.dart';
import 'exercise_progress.dart';

typedef CarryVariant = ({
  int? kettlebells,
  CarryLaterality? laterality,
  CarryPosition? position,
});

CarryVariant carryVariant(WorkoutSet set) => (
  kettlebells: set.carryKettlebellCount,
  laterality: set.carryLaterality,
  position: set.carryPosition,
);

bool comparableCarry(CarryVariant variant) =>
    (variant.kettlebells == 1 || variant.kettlebells == 2) &&
    variant.laterality != null &&
    variant.position != null;

String carryVariantLabel(CarryVariant value) => [
  value.kettlebells == null
      ? 'Broj girji nepoznat'
      : '${value.kettlebells} girja/e',
  switch (value.laterality) {
    CarryLaterality.unilateral => 'Jednostrano',
    CarryLaterality.bilateral => 'Obostrano',
    null => 'Strana nepoznata',
  },
  switch (value.position) {
    CarryPosition.sides => 'Uz tijelo',
    CarryPosition.overhead => 'Iznad glave',
    null => 'Položaj nepoznat',
  },
  if (!comparableCarry(value)) 'bez osobnog rekorda',
].join(' · ');

List<ProgressMetric> metricsFor(MeasurementProfile profile) =>
    switch (profile) {
      MeasurementProfile.cardio || MeasurementProfile.assessment => [
        ProgressMetric.activeDuration,
        ProgressMetric.maxSpeed,
        ProgressMetric.totalDistance,
        ProgressMetric.maxCadence,
      ],
      MeasurementProfile.isometric => [
        ProgressMetric.activeDuration,
        ProgressMetric.longestSet,
        ProgressMetric.maxLoad,
      ],
      MeasurementProfile.loadedCarry => [
        ProgressMetric.carryWeight,
        ProgressMetric.totalDistance,
        ProgressMetric.activeDuration,
      ],
      MeasurementProfile.conditioning => [
        ProgressMetric.totalReps,
        ProgressMetric.activeDuration,
        ProgressMetric.maxLoad,
      ],
      MeasurementProfile.plyometrics => [
        ProgressMetric.totalReps,
        ProgressMetric.jumpHeight,
        ProgressMetric.boxHeight,
      ],
      MeasurementProfile.mobility => [ProgressMetric.activeDuration],
      _ => const [],
    };

class ModalityProgress {
  ModalityProgress(this.profile, this.points, this.carries, this.selectedCarry);
  final MeasurementProfile profile;
  final List<ExerciseProgressPoint> points;
  final List<CarryVariant> carries;
  final CarryVariant? selectedCarry;

  /// Carry records only compare an explicitly identified carry configuration.
  /// Only the actual highest weight is a record; varying distance/time are
  /// shown as descriptive totals, not assumed comparable performance.
  ExerciseProgressPoint? get carryRecord {
    final variant = selectedCarry;
    if (variant == null || !comparableCarry(variant)) return null;
    return record(ProgressMetric.carryWeight);
  }

  ExerciseProgressPoint? record(ProgressMetric metric) {
    ExerciseProgressPoint? result;
    for (final point in points) {
      final reading = point.metrics[metric];
      if (reading?.value == null || reading!.partial) continue;
      if (result == null || reading.value! > result.metrics[metric]!.value!) {
        result = point;
      }
    }
    return result;
  }
}

num? _actual(num? number) =>
    number != null && number.isFinite && number >= 0 ? number : null;
num? _reps(WorkoutSet set) =>
    set.repetitions != null && validRepetitions(set.repetitions!)
    ? set.repetitions
    : null;
num? _load(WorkoutSet set) =>
    (set.resistanceMode == null ||
            set.resistanceMode == ResistanceMode.externalWeight) &&
        set.assistanceKg == null &&
        (set.resistanceBand == null || set.resistanceBand!.trim().isEmpty)
    ? _actual(set.weightKg)
    : null;

MetricReading? _reading(ProgressMetric metric, List<WorkoutSet> sets) {
  final values = [
    for (final set in sets)
      switch (metric) {
        ProgressMetric.totalReps => _reps(set),
        ProgressMetric.activeDuration ||
        ProgressMetric.longestSet => _actual(set.durationSeconds),
        ProgressMetric.maxSpeed => _actual(set.speedKmh),
        ProgressMetric.totalDistance => _actual(set.distanceMeters),
        ProgressMetric.maxCadence => _actual(set.cadenceRpm),
        ProgressMetric.maxLoad || ProgressMetric.carryWeight => _load(set),
        ProgressMetric.jumpHeight => _actual(set.jumpHeightCm),
        ProgressMetric.boxHeight => _actual(set.boxHeightCm),
      },
  ];
  final recorded = values.whereType<num>().toList();
  if (recorded.isEmpty) return null;
  final total =
      metric == ProgressMetric.totalReps ||
      metric == ProgressMetric.activeDuration ||
      metric == ProgressMetric.totalDistance;
  if (total) {
    final sum = exactRecordedSum(recorded);
    return sum == null
        ? null
        : MetricReading(sum, partial: recorded.length < sets.length);
  }
  final max = recorded.reduce((a, b) => a >= b ? a : b);
  return MetricReading(formatMeasurement(max));
}

/// The strength projection provides identical dates, exclusion and original
/// set order. Other modalities derive only their recorded metrics from it;
/// rest seconds are never counted as active work, and missing values stay null.
ModalityProgress calculateModalityProgress(
  Iterable<WorkoutSession> history,
  String exerciseId,
  MeasurementProfile profile, {
  Set<String> excludedSessionIds = const {},
  CarryVariant? selectedCarry,
}) {
  final base = calculateExerciseProgress(
    history,
    exerciseId,
    excludedSessionIds: excludedSessionIds,
  );
  final carries = profile == MeasurementProfile.loadedCarry
      ? <CarryVariant>{
          for (final point in base.points.reversed)
            for (final set in point.sets) carryVariant(set),
        }.toList()
      : <CarryVariant>[];
  final selected = carries.contains(selectedCarry)
      ? selectedCarry
      : carries.where(comparableCarry).firstOrNull ?? carries.firstOrNull;
  final points = [
    for (final point in base.points)
      ExerciseProgressPoint(
        sessionId: point.sessionId,
        completedAt: point.completedAt,
        weightKg: point.weightKg,
        repetitions: point.repetitions,
        sets: point.sets,
        totalRepetitionsLabel: point.totalRepetitionsLabel,
        totalRepetitionsPartial: point.totalRepetitionsPartial,
        metrics: Map.unmodifiable({
          for (final metric in metricsFor(profile))
            metric: ?_reading(
              metric,
              selected == null
                  ? point.sets
                  : point.sets
                        .where((set) => carryVariant(set) == selected)
                        .toList(),
            ),
        }),
      ),
  ];
  return ModalityProgress(
    profile,
    List.unmodifiable(points),
    List.unmodifiable(carries),
    selected,
  );
}
