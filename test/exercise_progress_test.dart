import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/progress/exercise_progress.dart';
import 'package:gymlog/features/progress/progress_chart.dart';
import 'package:gymlog/features/workout/workout_session.dart';

WorkoutSession session(
  String id,
  int day,
  List<WorkoutSet> sets, {
  String exerciseId = 'cucanj',
  bool completed = true,
}) => WorkoutSession(
  id: id,
  startedAt: DateTime.utc(2025, 1, day, 9),
  completedAt: completed ? DateTime.utc(2025, 1, day, 10) : null,
  exercises: [
    WorkoutExercise(
      exerciseId: exerciseId,
      exerciseName: 'Synthetic exercise',
      sets: sets,
    ),
  ],
);

void main() {
  test(
    'actual maximum, matching repetitions, deterministic ties and dates',
    () {
      final result = calculateExerciseProgress([
        session('c', 3, [
          const WorkoutSet(id: '1', weightKg: 52.5, repetitions: 7),
          const WorkoutSet(id: '2', weightKg: 52.5, repetitions: 8),
          const WorkoutSet(id: '3', weightKg: 40, repetitions: 12),
        ]),
        session('a', 1, [
          const WorkoutSet(id: '4', weightKg: 50, repetitions: 10),
        ]),
        session('b', 2, [
          const WorkoutSet(id: '5', weightKg: 50, repetitions: 9),
        ]),
        session('other', 4, [
          const WorkoutSet(id: '6', weightKg: 100, repetitions: 50),
        ], exerciseId: 'bugarski-cucanj'),
        session('draft', 5, [
          const WorkoutSet(id: '7', weightKg: 200, repetitions: 1),
        ], completed: false),
      ], 'cucanj');
      expect(result.points.map((p) => p.sessionId), ['a', 'b', 'c']);
      expect(result.current!.weightKg, 52.5);
      expect(result.current!.repetitions, 8);
      expect(result.previous!.weightKg, 50);
      expect(result.previous!.repetitions, 9);
      expect(result.weightRecord, same(result.current));
      expect(result.repRecord!.repetitions, 12);
      expect(result.repRecord!.weightKg, 40);
      expect(result.weightChangeKg, 2.5);
      expect(result.weightChangePercent, closeTo(5, .00001));
    },
  );

  test(
    'missing measurements, invalid values and distinct resistance modes',
    () {
      final result = calculateExerciseProgress([
        session('weight-only', 1, [
          const WorkoutSet(id: '1', weightKg: 12.5),
          const WorkoutSet(id: '2', weightKg: 10, repetitions: 8),
        ]),
        session('bodyweight', 2, [
          const WorkoutSet(
            id: '3',
            resistanceMode: ResistanceMode.bodyweight,
            repetitions: 10,
          ),
          const WorkoutSet(
            id: '4',
            resistanceMode: ResistanceMode.assisted,
            assistanceKg: 40,
            repetitions: 12,
          ),
          const WorkoutSet(
            id: '5',
            resistanceMode: ResistanceMode.band,
            weightKg: 200,
            repetitions: 5,
          ),
          const WorkoutSet(id: '6', weightKg: double.nan, repetitions: -1),
        ]),
        session('explicit-zero', 3, [
          const WorkoutSet(id: '7', weightKg: 0, repetitions: 0),
        ]),
        session('empty', 4, [const WorkoutSet(id: '8', durationSeconds: 30)]),
      ], 'cucanj');
      expect(result.points.map((p) => p.weightKg), [12.5, null, 0, null]);
      expect(result.points.map((p) => p.repetitions), [null, 12, 0, null]);
      expect(result.points[1].repetitionsOnly, isTrue);
      expect(result.weightRecord!.weightKg, 12.5);
      expect(result.weightRecord!.repetitions, isNull);
      expect(result.repRecord!.repetitions, 12);
      expect(result.repRecord!.weightKg, isNull);
      expect(result.weightChangeKg, isNull);
      expect(result.weightChangePercent, isNull);
    },
  );

  test('zero baseline returns kg difference but not percentage', () {
    final result = calculateExerciseProgress([
      session('a', 1, [const WorkoutSet(id: '1', weightKg: 0)]),
      session('b', 2, [const WorkoutSet(id: '2', weightKg: 5)]),
    ], 'cucanj');
    expect(result.weightChangeKg, 5);
    expect(result.weightChangePercent, isNull);
  });

  test('comparisons do not skip a completed workout with missing weight', () {
    final result = calculateExerciseProgress([
      session('a', 1, [const WorkoutSet(id: '1', weightKg: 5)]),
      session('b', 2, [const WorkoutSet(id: '2', repetitions: 10)]),
      session('c', 3, [const WorkoutSet(id: '3', weightKg: 6)]),
    ], 'cucanj');
    expect(result.previous!.weightKg, isNull);
    expect(result.weightChangeKg, isNull);
    expect(result.weightChangePercent, isNull);
  });

  test(
    'empty, single session, conflict exclusion and same-time stable IDs',
    () {
      final result = calculateExerciseProgress(
        [
          session('b', 1, [const WorkoutSet(id: '1', weightKg: 4)]),
          session('a', 1, [const WorkoutSet(id: '2', weightKg: 5)]),
          session('conflict', 2, [const WorkoutSet(id: '3', weightKg: 100)]),
        ],
        'cucanj',
        excludedSessionIds: {'conflict'},
      );
      expect(result.points.map((p) => p.sessionId), ['a', 'b']);
      expect(result.weightChangeKg, -1);
      expect(result.weightChangePercent, -20);
      final empty = calculateExerciseProgress([], 'cucanj');
      expect(empty.current, isNull);
      expect(empty.weightRecord, isNull);
      final single = calculateExerciseProgress([
        session('a', 1, [const WorkoutSet(id: '1', weightKg: 0)]),
      ], 'cucanj');
      expect(single.current!.weightKg, 0);
      expect(single.previous, isNull);
      expect(single.weightChangeKg, isNull);
      expect(single.weightRecord!.weightKg, 0);
    },
  );

  test(
    'one point for multiple exercise entries, stable equal-set ordering',
    () {
      final base = session('a', 1, []);
      final result = calculateExerciseProgress([
        WorkoutSession(
          id: base.id,
          startedAt: base.startedAt,
          completedAt: base.completedAt,
          exercises: [
            WorkoutExercise(
              exerciseId: 'cucanj',
              exerciseName: 'Synthetic',
              sets: [const WorkoutSet(id: '1', weightKg: 40)],
            ),
            WorkoutExercise(
              exerciseId: 'cucanj',
              exerciseName: 'Synthetic renamed',
              sets: [const WorkoutSet(id: '2', weightKg: 40, repetitions: 0)],
            ),
            WorkoutExercise(
              exerciseId: 'other',
              exerciseName: 'Synthetic',
              sets: [const WorkoutSet(id: '3', weightKg: 99, repetitions: 9)],
            ),
          ],
        ),
      ], 'cucanj');
      expect(result.points.single.weightKg, 40);
      expect(result.points.single.repetitions, 0);
    },
  );

  test(
    'chart breaks at missing values and renders explicitly recorded zero',
    () {
      expect(progressChartSegments([10, null, 0, 5, null, 6]), [
        [0],
        [2, 3],
        [5],
      ]);
      expect(progressChartSegments([null, null]), isEmpty);
      expect(
        progressChartSegments(
          [5, 6, 8, 9],
          repetitionsOnly: [false, false, true, false],
        ),
        [
          [0, 1],
          [2],
          [3],
        ],
      );
      expect(progressChartSegments([double.nan, -1, 0]), [
        [2],
      ]);
    },
  );
}
