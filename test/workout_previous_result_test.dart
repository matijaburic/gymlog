import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/workout/workout_previous_result.dart';
import 'package:gymlog/features/workout/workout_session.dart';

void main() {
  WorkoutSession session(
    String id,
    int day,
    List<WorkoutExercise> entries, {
    bool completed = true,
  }) => WorkoutSession(
    id: id,
    startedAt: DateTime.utc(2025, 1, day),
    completedAt: completed ? DateTime.utc(2025, 1, day, 1) : null,
    exercises: entries,
  );
  WorkoutExercise exercise(String id, List<WorkoutSet> sets) =>
      WorkoutExercise(exerciseId: id, exerciseName: 'Synthetic', sets: sets);

  test('latest exact ID keeps missing measurements and ordered entries', () {
    final history = [
      session('draft', 5, [
        exercise('a', const [WorkoutSet(id: 'draft', repetitions: 99)]),
      ], completed: false),
      session('different-variant', 4, [
        exercise('other', const [WorkoutSet(id: 'different', repetitions: 90)]),
      ]),
      session('latest', 3, [
        exercise('a', const [WorkoutSet(id: 'missing')]),
        exercise('a', const [WorkoutSet(id: 'zero', repetitions: 0)]),
      ]),
      session('old', 2, [
        exercise('a', const [WorkoutSet(id: 'old', repetitions: 20)]),
      ]),
    ];
    final result = previousExerciseResult('a', history)!;
    expect(result.completedAt, DateTime.utc(2025, 1, 3, 1));
    expect(result.sets.map((set) => set.id), ['missing', 'zero']);
    expect(previousSetLabel(result.sets.first), 'Nema mjerenja');
    expect(previousSetLabel(result.sets.last), '0 pon.');
    expect(previousExerciseResult('not-present', history), isNull);
    final empty = previousExerciseResult('a', [
      session('empty', 5, [exercise('a', [])]),
      ...history,
    ]);
    expect(empty!.sets, isEmpty);
  });

  test(
    'set labels retain exact weight, repetitions and other recorded units',
    () {
      expect(
        previousSetLabel(
          const WorkoutSet(id: 'weights', weightKg: 47.5, repetitions: 5.5),
        ),
        '47,5 kg × 5,5 pon.',
      );
      expect(
        previousSetLabel(
          const WorkoutSet(
            id: 'running',
            durationSeconds: 75,
            distanceMeters: 200,
            speedKmh: 12.5,
            cadenceRpm: 90,
            restSeconds: 15,
          ),
        ),
        'Trajanje: 75 s · Udaljenost: 200 m · Brzina: 12,5 km/h · Odmor: 15 s · Kadenca: 90 o/min',
      );
      expect(
        previousSetLabel(
          const WorkoutSet(
            id: 'assisted',
            resistanceMode: ResistanceMode.assisted,
            repetitions: 4,
            assistanceKg: 25,
          ),
        ),
        '4 pon. · Potpomognuto · Pomoć: 25 kg',
      );
      expect(
        previousSetLabel(
          const WorkoutSet(
            id: 'carry',
            weightKg: 48,
            distanceMeters: 20,
            carryKettlebellCount: 2,
            carryPosition: CarryPosition.overhead,
          ),
        ),
        '48 kg · Udaljenost: 20 m · Broj girji: 2 · Girje iznad glave',
      );
    },
  );
}
