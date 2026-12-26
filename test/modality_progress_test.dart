import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/progress/exercise_progress.dart';
import 'package:gymlog/features/progress/modality_progress.dart';
import 'package:gymlog/features/workout/exercise.dart';
import 'package:gymlog/features/workout/workout_session.dart';

import 'exercise_progress_test.dart' show session;

void main() {
  test(
    'Cardio sums active seconds only; partial distance and missing gaps',
    () {
      final result = calculateModalityProgress(
        [
          session('a', 1, const [
            WorkoutSet(
              id: '1',
              durationSeconds: 75,
              restSeconds: 30,
              distanceMeters: 10.1,
              speedKmh: 9.5,
              cadenceRpm: 80,
            ),
            WorkoutSet(
              id: '2',
              durationSeconds: 15,
              restSeconds: 10,
              distanceMeters: 10.2,
              speedKmh: 12.5,
            ),
            WorkoutSet(id: '3', durationSeconds: 0, cadenceRpm: 85.5),
          ], exerciseId: 'air-bike'),
          session('b', 2, const [
            WorkoutSet(id: '4', cadenceRpm: 70),
          ], exerciseId: 'air-bike'),
          session('excluded', 3, const [
            WorkoutSet(id: '5', durationSeconds: 200),
          ], exerciseId: 'air-bike'),
          session('other', 4, const [
            WorkoutSet(id: '6', durationSeconds: 300),
          ]),
        ],
        'air-bike',
        MeasurementProfile.cardio,
        excludedSessionIds: {'excluded'},
      );
      expect(result.points.map((p) => p.sessionId), ['a', 'b']);
      final first = result.points.first.metrics;
      expect(first[ProgressMetric.activeDuration]!.value, 90);
      expect(first[ProgressMetric.activeDuration]!.partial, isFalse);
      expect(first[ProgressMetric.totalDistance]!.label, '20,3');
      expect(first[ProgressMetric.totalDistance]!.partial, isTrue);
      expect(first[ProgressMetric.maxSpeed]!.value, 12.5);
      expect(first[ProgressMetric.maxCadence]!.value, 85.5);
      expect(result.points.last.metrics[ProgressMetric.activeDuration], isNull);
      expect(result.points.first.sets.map((s) => s.id), ['1', '2', '3']);
    },
  );

  test('Isometric uses recorded total, longest and additional weight', () {
    final result = calculateModalityProgress(
      [
        session('a', 1, const [
          WorkoutSet(id: '1', durationSeconds: 45, weightKg: 8.5),
          WorkoutSet(id: '2', durationSeconds: 60),
          WorkoutSet(id: '3', weightKg: 9.5),
        ], exerciseId: 'wall-sit'),
      ],
      'wall-sit',
      MeasurementProfile.isometric,
    );
    final metrics = result.points.single.metrics;
    expect(metrics[ProgressMetric.activeDuration]!.value, 105);
    expect(metrics[ProgressMetric.activeDuration]!.partial, isTrue);
    expect(metrics[ProgressMetric.longestSet]!.value, 60);
    expect(metrics[ProgressMetric.maxLoad]!.value, 9.5);
  });

  test(
    'Carry variants never double weight or award unknown configuration records',
    () {
      const known = WorkoutSet(
        id: '1',
        weightKg: 48,
        distanceMeters: 30,
        carryKettlebellCount: 2,
        carryLaterality: CarryLaterality.bilateral,
        carryPosition: CarryPosition.sides,
      );
      const unknown = WorkoutSet(id: '2', weightKg: 99, durationSeconds: 20);
      const overhead = WorkoutSet(
        id: '3',
        weightKg: 24,
        durationSeconds: 60,
        carryKettlebellCount: 1,
        carryLaterality: CarryLaterality.unilateral,
        carryPosition: CarryPosition.overhead,
      );
      final history = [
        session('a', 1, const [
          known,
          unknown,
          overhead,
        ], exerciseId: 'farmers-carry'),
        session('b', 2, const [
          WorkoutSet(
            id: '4',
            weightKg: 36,
            durationSeconds: 45,
            carryKettlebellCount: 2,
            carryLaterality: CarryLaterality.bilateral,
            carryPosition: CarryPosition.sides,
          ),
        ], exerciseId: 'farmers-carry'),
      ];
      ModalityProgress selected(WorkoutSet set) => calculateModalityProgress(
        history,
        'farmers-carry',
        MeasurementProfile.loadedCarry,
        selectedCarry: carryVariant(set),
      );
      final sides = selected(known);
      expect(sides.carries.length, 3);
      expect(
        sides.points.map((p) => p.metrics[ProgressMetric.carryWeight]!.value),
        [48, 36],
      );
      expect(sides.carryRecord!.sessionId, 'a');
      expect(sides.points.first.sets.length, 3);
      expect(sides.points.last.metrics[ProgressMetric.totalDistance], isNull);
      final noVariant = selected(unknown);
      expect(noVariant.carryRecord, isNull);
      expect(
        noVariant.points.first.metrics[ProgressMetric.carryWeight]!.value,
        99,
      );
      expect(noVariant.points.last.metrics, isEmpty);
      expect(
        selected(overhead)
            .carryRecord!
            .metrics[ProgressMetric.carryWeight]!
            .value,
        24,
      );
    },
  );

  test(
    'Strength and conditioning totals preserve fractions and mark missing reps',
    () {
      final history = [
        session('a', 1, const [
          WorkoutSet(id: '1', weightKg: 20, repetitions: 4.5),
          WorkoutSet(id: '2', weightKg: 20, repetitions: 3.25),
          WorkoutSet(id: '3', durationSeconds: 30),
        ]),
      ];
      final strength = calculateExerciseProgress(history, 'cucanj');
      expect(strength.points.single.totalRepetitionsLabel, '7,75');
      expect(strength.points.single.totalRepetitionsPartial, isTrue);
      expect(strength.points.single.totalRepetitions, 7.75);
      final conditioning = calculateModalityProgress(
        history,
        'cucanj',
        MeasurementProfile.conditioning,
      );
      expect(
        conditioning.points.single.metrics[ProgressMetric.totalReps]!.label,
        '7,75',
      );
      expect(
        conditioning.points.single.metrics[ProgressMetric.totalReps]!.partial,
        isTrue,
      );
      expect(
        conditioning
            .points
            .single
            .metrics[ProgressMetric.activeDuration]!
            .partial,
        isTrue,
      );
    },
  );
}
