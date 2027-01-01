import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/trainer/personal_workout_sharing.dart';
import 'package:gymlog/features/workout/workout_session.dart';

void main() {
  test(
    'shared references remain read-only projection, stable and counted once',
    () {
      final workout = WorkoutSession(
        id: 'a' * 32,
        startedAt: DateTime.utc(2026, 9, 9),
        completedAt: DateTime.utc(2026, 9, 9),
        exercises: [
          WorkoutExercise(
            exerciseId: 'bench-press',
            exerciseName: 'Bench press',
            sets: [const WorkoutSet(id: 'a', repetitions: 8.5, weightKg: 50)],
          ),
        ],
      );
      final share = SharedPersonalWorkout('synthetic-client', workout);
      final entries = combineSharedPersonalHistory([], [share, share]);
      expect(entries, hasLength(1));
      expect(isSharedPersonalView(entries.single), isTrue);
      expect(entries.single.completedAt, workout.completedAt);
      expect(entries.single.exercises.single.sets.single.repetitions, 8.5);
      expect(workout.id, 'a' * 32);
      expect(combineSharedPersonalHistory([workout], [share]), [workout]);
      final other = WorkoutSession(
        id: workout.id,
        startedAt: workout.startedAt,
        completedAt: workout.completedAt,
        exercises: [
          WorkoutExercise(
            exerciseId: 'bench-press',
            exerciseName: 'Bench press',
            sets: [const WorkoutSet(id: 'b', repetitions: 3, weightKg: 25)],
          ),
        ],
      );
      final distinct = combineSharedPersonalHistory([other], [share]);
      expect(distinct, hasLength(2));
      expect(distinct.map((row) => row.id).toSet(), hasLength(2));
    },
  );
}
