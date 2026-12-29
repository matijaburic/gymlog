import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/import/workout_notes.dart';
import 'package:gymlog/features/workout/exercise.dart';
import 'package:gymlog/features/workout/exercise_catalog.dart';

void main() {
  test('preserves chronological date, set order, weights and fractions', () {
    final rows = parseWorkoutNotes(
      '14.10.2020.\nRavni bench 40x8,7,6\n'
      'Cucanj 40x8 45x7,6.5\n2020-10-15\nAir bike 3x30 s',
      predefinedExercises,
      commaMode: ImportCommaMode.setSeparator,
    );
    expect(rows.every((row) => row.ready), isTrue);
    expect(rows[0].date, DateTime(2020, 10, 14, 12));
    expect(rows[0].exercise!.id, 'bench-press');
    expect(rows[0].sets.map((set) => set.repetitions), [8, 7, 6]);
    expect(rows[1].sets.map((set) => set.weightKg), [40, 45, 45]);
    expect(rows[1].sets.map((set) => set.repetitions), [8, 7, 6.5]);
    expect(rows[2].sets.map((set) => set.durationSeconds), [30, 30, 30]);
    expect(rows[2].sets.every((set) => set.weightKg == null), isTrue);
    expect(rows[2].date, DateTime(2020, 10, 15, 12));
    expect(workoutNotesCsv(rows), contains('2020-10-14;"bench-press";'));
  });

  test('ambiguous decimal comma must be explicitly resolved', () {
    const input = '2020-10-14\nBench press 40x5,5';
    final rows = parseWorkoutNotes(input, predefinedExercises);
    expect(rows.single.problem, ImportProblem.ambiguousComma);
    expect(() => workoutNotesCsv(rows), throwsFormatException);
    final decimal = rows.single.resolve(
      rows.single.exercise!,
      ImportCommaMode.decimalSeparator,
    );
    expect(decimal.sets.single.repetitions, 5.5);
    final sequence = rows.single.resolve(
      rows.single.exercise!,
      ImportCommaMode.setSeparator,
    );
    expect(sequence.sets.map((set) => set.repetitions), [5, 5]);
  });

  test('unknown exercise remains visible and can be resolved explicitly', () {
    final rows = parseWorkoutNotes(
      '2020-10-14\nNovi potisak 42x8;7.5',
      predefinedExercises,
    );
    expect(rows.single.problem, ImportProblem.unknownExercise);
    expect(rows.single.name, 'Novi potisak');
    expect(rows.single.source, 'Novi potisak 42x8;7.5');
    final custom = Exercise(
      id: 'custom-fixture',
      name: 'Novi potisak',
      muscleGroup: MuscleGroup.chest,
      type: ExerciseType.strength,
      isCustom: true,
    );
    final resolved = rows.single.resolve(custom, ImportCommaMode.unconfirmed);
    expect(resolved.exercise!.id, custom.id);
    expect(resolved.sets.map((set) => set.repetitions), [8, 7.5]);
    expect(workoutNotesCsv([resolved]), contains('"custom-fixture"'));
  });

  test('does not silently inherit date after invalid date', () {
    final rows = parseWorkoutNotes(
      'Bench press 40x8\n2020-10-14\nBench press 40x8\n'
      '31.02.2020.\nBench press 40x8',
      predefinedExercises,
    );
    expect(rows.map((row) => row.problem), [
      ImportProblem.missingDate,
      null,
      ImportProblem.invalidDate,
      ImportProblem.missingDate,
    ]);
  });

  test(
    'honors confirmed minutes notation, leaves other notation unresolved',
    () {
      final rows = parseWorkoutNotes(
        '2020-10-14\nBočni plank 1.15 min; 45 s\nAir bike 1.5 min',
        predefinedExercises,
      );
      expect(rows[0].sets.map((set) => set.durationSeconds), [75, 45]);
      expect(rows[1].problem, ImportProblem.unsupportedMeasurements);
    },
  );

  test('carry weight is total and unrecorded fields stay null', () {
    final rows = parseWorkoutNotes(
      "2020-10-14\nFarmer's carry 48 kg 30 m; 24 kg 45 s",
      predefinedExercises,
    );
    expect(rows.single.ready, isTrue);
    expect(rows.single.sets[0].weightKg, 48);
    expect(rows.single.sets[0].distanceMeters, 30);
    expect(rows.single.sets[0].carryKettlebellCount, isNull);
    expect(rows.single.sets[1].weightKg, 24);
    expect(rows.single.sets[1].durationSeconds, 45);
  });

  test(
    'retired exercise, unsupported data and huge counts are not committed',
    () {
      final rows = parseWorkoutNotes(
        '2020-10-14\nKF1 test 15\nAir bike 999x10 s\n'
        'Bench press 40x8 invalid',
        predefinedExercises,
      );
      expect(rows.map((row) => row.problem), [
        ImportProblem.retiredExercise,
        ImportProblem.tooManySets,
        ImportProblem.unsupportedMeasurements,
      ]);
    },
  );
  test('repeated date header must be resolved rather than silently merged', () {
    final rows = parseWorkoutNotes(
      '2020-10-14\nBench press 40x8\n14.10.2020.\nBench press 45x8',
      predefinedExercises,
    );
    expect(rows.map((row) => row.problem), [
      null,
      ImportProblem.repeatedDate,
      ImportProblem.missingDate,
    ]);
  });
  test('explicit mixed metrics preserve units and reject irrelevant or duplicate fields', () {
    final rows = parseWorkoutNotes(
      '14.10.2020.\nAir bike s=30 kmh=12,5 rpm=45 rest=20 m=100; s=40 rpm=50\n'
      'Farmer’s carry kg=48 m=30 bells=2 side=bilateral position=sides\n'
      'Air bike s=30 kg=20\nBench press kg=40 reps=6,5 reps=8',
      predefinedExercises,
    );
    expect(rows[0].ready, isTrue);
    expect(rows[0].sets[0].speedKmh, 12.5);
    expect(rows[0].sets[0].cadenceRpm, 45);
    expect(rows[0].sets[0].restSeconds, 20);
    expect(rows[0].sets[0].distanceMeters, 100);
    expect(rows[0].sets[1].distanceMeters, isNull);
    expect(rows[1].ready, isTrue);
    expect(rows[1].sets.single.weightKg, 48);
    expect(rows[1].sets.single.carryKettlebellCount, 2);
    expect(rows[2].problem, ImportProblem.unsupportedMeasurements);
    expect(rows[3].problem, ImportProblem.unsupportedMeasurements);
    expect(
      workoutNotesCsv(rows.take(2)),
      contains('speed_kmh;cadence_rpm;rest_seconds'),
    );
  });
  test('retired assessment cannot be remapped into a workout exercise', () {
    final row = parseWorkoutNotes(
      '14.10.2020.\nKF1 test 15',
      predefinedExercises,
    ).single;
    expect(row.problem, ImportProblem.retiredExercise);
    final remapped = row.resolve(
      predefinedExercises.firstWhere((e) => e.id == 'bench-press'),
      ImportCommaMode.unconfirmed,
      correctedMeasurements: '40x8',
    );
    expect(remapped.problem, ImportProblem.retiredExercise);
    expect(remapped.sets, isEmpty);
  });
}
