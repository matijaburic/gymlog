import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
      expect(result.current!.totalRepetitions, 27);
      expect(result.current!.sets.map((set) => set.id), ['1', '2', '3']);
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
      expect(result.points.map((p) => p.repetitions), [null, null, 0, null]);
      expect(result.points.map((p) => p.totalRepetitions), [8, 27, 0, null]);
      expect(result.points[1].hasVariant, isFalse);
      expect(result.weightRecord!.weightKg, 12.5);
      expect(result.weightRecord!.repetitions, isNull);
      expect(result.repRecord!.repetitions, 8);
      expect(result.repRecord!.weightKg, 10);
      expect(result.weightChangeKg, isNull);
      expect(result.weightChangePercent, isNull);
    },
  );

  test(
    'variants isolate bodyweight, exact assistance, band and external records',
    () {
      final history = [
        session('a', 1, [
          const WorkoutSet(
            id: 'a1',
            resistanceMode: ResistanceMode.bodyweight,
            repetitions: 8,
          ),
          const WorkoutSet(
            id: 'a2',
            resistanceMode: ResistanceMode.assisted,
            assistanceKg: 20,
            repetitions: 15,
          ),
          const WorkoutSet(
            id: 'a3',
            resistanceMode: ResistanceMode.band,
            resistanceBand: 'red',
            repetitions: 30,
          ),
          const WorkoutSet(id: 'a4', weightKg: 10, repetitions: 5),
        ]),
        session('b', 2, [
          const WorkoutSet(
            id: 'b1',
            resistanceMode: ResistanceMode.assisted,
            assistanceKg: 40,
            repetitions: 40,
          ),
          const WorkoutSet(
            id: 'b2',
            resistanceMode: ResistanceMode.band,
            resistanceBand: 'blue',
            repetitions: 35,
          ),
        ]),
        session('c', 5, [
          const WorkoutSet(
            id: 'c1',
            resistanceMode: ResistanceMode.bodyweight,
            repetitions: 10,
          ),
          const WorkoutSet(
            id: 'c2',
            resistanceMode: ResistanceMode.assisted,
            assistanceKg: 20,
            repetitions: 16,
          ),
          const WorkoutSet(
            id: 'c3',
            resistanceMode: ResistanceMode.band,
            resistanceBand: 'red',
            repetitions: 29,
          ),
          const WorkoutSet(
            id: 'c4',
            resistanceMode: ResistanceMode.externalWeight,
            weightKg: 12,
            repetitions: 6,
          ),
        ]),
      ];
      final external = calculateExerciseProgress(history, 'cucanj');
      expect(external.variants, hasLength(6));
      expect(external.repRecord!.repetitions, 6);
      expect(external.points.map((p) => p.repetitions), [5, null, 6]);
      expect(external.points.map((p) => p.totalRepetitions), [58, 75, 61]);
      ExerciseProgress select(bool Function(ProgressVariant) predicate) =>
          calculateExerciseProgress(
            history,
            'cucanj',
            selectedVariant: external.variants.singleWhere(predicate),
          );
      final body = select((v) => v.mode == ResistanceMode.bodyweight);
      expect(body.points.map((p) => p.repetitions), [8, null, 10]);
      expect(body.points.map((p) => p.totalRepetitions), [58, 75, 61]);
      expect(body.repRecord!.repetitions, 10);
      final assisted = select((v) => v.assistanceKg == 20);
      expect(assisted.points.map((p) => p.repetitions), [15, null, 16]);
      expect(assisted.repRecord!.repetitions, 16);
      expect(assisted.weightRecord, isNull);
      expect(assisted.weightChangeKg, isNull);
      expect(select((v) => v.assistanceKg == 40).repRecord!.repetitions, 40);
      expect(select((v) => v.band == 'red').repRecord!.repetitions, 30);
      expect(select((v) => v.band == 'blue').repRecord!.repetitions, 35);
    },
  );

  test('unrecorded assistance, band or mixed metadata cannot set records', () {
    final history = [
      session('a', 1, [
        const WorkoutSet(
          id: '1',
          resistanceMode: ResistanceMode.assisted,
          repetitions: 15,
        ),
        const WorkoutSet(
          id: '2',
          resistanceMode: ResistanceMode.assisted,
          repetitions: 30,
        ),
        const WorkoutSet(
          id: '3',
          resistanceMode: ResistanceMode.band,
          repetitions: 40,
        ),
        const WorkoutSet(id: '4', repetitions: 99),
        const WorkoutSet(
          id: '5',
          resistanceMode: ResistanceMode.bodyweight,
          weightKg: 10,
          repetitions: 12,
        ),
      ]),
      session('b', 2, [
        const WorkoutSet(
          id: '6',
          resistanceMode: ResistanceMode.assisted,
          repetitions: 22,
        ),
      ]),
    ];
    final first = calculateExerciseProgress(history, 'cucanj');
    expect(first.variants, hasLength(4));
    for (final variant in first.variants) {
      final result = calculateExerciseProgress(
        history,
        'cucanj',
        selectedVariant: variant,
      );
      expect(variant.comparable, isFalse);
      expect(result.repRecord, isNull);
      expect(result.weightRecord, isNull);
      expect(result.weightChangeKg, isNull);
    }
    final assisted = calculateExerciseProgress(
      history,
      'cucanj',
      selectedVariant: first.variants.singleWhere(
        (v) => v.mode == ResistanceMode.assisted,
      ),
    );
    expect(assisted.points.map((p) => p.repetitions), [null, 22]);
    expect(assisted.points.first.uncomparedRepetitions, [15, 30]);
    expect(progressChartSegments([3, 5, null, 8], connect: false), [
      [0],
      [1],
      [3],
    ]);
  });

  test('zero assistance is recorded, not unknown; band labels are exact', () {
    final history = [
      session('a', 1, [
        const WorkoutSet(
          id: '1',
          resistanceMode: ResistanceMode.assisted,
          assistanceKg: 0,
          repetitions: 4,
        ),
        const WorkoutSet(
          id: '2',
          resistanceMode: ResistanceMode.assisted,
          repetitions: 50,
        ),
        const WorkoutSet(
          id: '3',
          resistanceMode: ResistanceMode.band,
          resistanceBand: 'light',
          repetitions: 6,
        ),
        const WorkoutSet(
          id: '4',
          resistanceMode: ResistanceMode.band,
          resistanceBand: 'Light',
          repetitions: 20,
        ),
        const WorkoutSet(
          id: '5',
          resistanceMode: ResistanceMode.band,
          resistanceBand: 'light',
          weightKg: 10,
          repetitions: 30,
        ),
      ]),
    ];
    final initial = calculateExerciseProgress(history, 'cucanj');
    expect(initial.variants, hasLength(5));
    final zero = initial.variants.singleWhere((v) => v.assistanceKg == 0);
    expect(zero.comparable, isTrue);
    expect(
      calculateExerciseProgress(
        history,
        'cucanj',
        selectedVariant: zero,
      ).repRecord!.repetitions,
      4,
    );
    final light = initial.variants.singleWhere(
      (v) => v.band == 'light' && v.comparable,
    );
    expect(
      calculateExerciseProgress(
        history,
        'cucanj',
        selectedVariant: light,
      ).repRecord!.repetitions,
      6,
    );
    final mixed = initial.variants.singleWhere(
      (v) => v.band == 'light' && !v.comparable,
    );
    expect(
      calculateExerciseProgress(
        history,
        'cucanj',
        selectedVariant: mixed,
      ).repRecord,
      isNull,
    );
  });

  test(
    'date coordinates reflect elapsed time including null sessions and ties',
    () {
      final dates = [
        1,
        2,
        2,
        11,
      ].map((day) => DateTime.utc(2025, 1, day)).toList();
      expect(progressDateFractions(dates), [0, .1, .1, 1]);
      expect(progressDateFractions([dates.first]), [.5]);
      expect(progressDateFractions([dates.first, dates.first]), [.5, .5]);
      expect(progressDateFractions([]), isEmpty);
      final positions = progressDateFractions(dates);
      final segments = progressChartSegments([4, null, 5, 6]);
      expect(
        segments
            .map((segment) => segment.map((i) => positions[i]).toList())
            .toList(),
        [
          [0],
          [.1, 1],
        ],
      );
    },
  );

  test('fractional reps affect actual ties, records and chart points without rounding', () {
    final result = calculateExerciseProgress([
      session('a', 1, [
        const WorkoutSet(id: 'a1', weightKg: 20, repetitions: 4),
      ]),
      session('b', 2, [
        const WorkoutSet(id: 'b1', weightKg: 20, repetitions: 4),
        const WorkoutSet(id: 'b2', weightKg: 20, repetitions: 4.5),
        const WorkoutSet(id: 'b3', weightKg: 15, repetitions: 7.25),
      ]),
      session('c', 3, [
        const WorkoutSet(id: 'c1', weightKg: 21, repetitions: 3.5),
      ]),
    ], 'cucanj');
    expect(result.points.map((p) => p.repetitions), [4, 4.5, 3.5]);
    expect(result.points.map((p) => p.totalRepetitions), [4, 15.75, 3.5]);
    expect(result.repRecord!.repetitions, 7.25);
    expect(result.repRecord!.weightKg, 15);
    expect(result.weightRecord!.repetitions, 3.5);
  });

  test(
    'totals preserve exact decimal sums and ignore missing measurements',
    () {
      final result = calculateExerciseProgress([
        session('a', 1, [
          const WorkoutSet(id: '1', weightKg: 20, repetitions: 0.1),
          const WorkoutSet(id: '2', weightKg: 30, repetitions: 0.2),
          const WorkoutSet(id: '3', weightKg: 40),
        ]),
        session('b', 2, [const WorkoutSet(id: '4', weightKg: 10)]),
        session('c', 3, [const WorkoutSet(id: '5', repetitions: 0)]),
      ], 'cucanj');
      expect(result.points.map((point) => point.totalRepetitionsLabel), [
        '0,3',
        null,
        '0',
      ]);
      expect(result.points.map((point) => point.totalRepetitions), [
        0.3,
        null,
        0,
      ]);
      expect(result.points.first.weightKg, 40);
      expect(result.points.first.repetitions, isNull);
      expect(result.repRecord!.repetitions, 0.2);
    },
  );

  test(
    'integer axis ticks enclose fractional values without rounding markers',
    () {
      final ticks = progressIntegerAxisTicks([13.5, null, 21.5]);
      expect(ticks, [10, 15, 20, 25]);
      final dates = [
        DateTime.utc(2025, 1, 1),
        DateTime.utc(2025, 1, 2),
        DateTime.utc(2025, 1, 3),
      ];
      final positions = progressChartPositions(
        [13.5, null, 21.5],
        dates,
        const Size(300, 164),
      );
      expect(positions[1], isNull);
      expect(
        positions.last!.dy,
        closeTo(152 - 140 * (21.5 - 10) / 15, .000001),
      );
      expect(
        positions.first!.dy,
        closeTo(152 - 140 * (13.5 - 10) / 15, .000001),
      );
      expect(progressChartHitIndices(positions, positions.last!), [2]);
    },
  );

  test(
    'integer axis ticks handle zero, singletons, narrow and large ranges',
    () {
      expect(progressIntegerAxisTicks([null, double.nan, -1]), isEmpty);
      expect(progressIntegerAxisTicks([0]), [0, 1]);
      expect(progressIntegerAxisTicks([4.5]), [3, 4, 5, 6]);
      for (final values in [
        [0.1, 0.2],
        [50.25, 50.75],
        [1000.25, 5000.75],
        [1e15, 1.01e15],
      ]) {
        final ticks = progressIntegerAxisTicks(values);
        expect(ticks.length, inInclusiveRange(2, 7));
        expect(ticks.first, lessThanOrEqualTo(values.first));
        expect(ticks.last, greaterThanOrEqualTo(values.last));
        expect(
          ticks,
          everyElement(
            predicate<double>((value) => value == value.truncateToDouble()),
          ),
        );
        final step = ticks[1] - ticks[0];
        expect(step, greaterThanOrEqualTo(1));
        for (var index = 1; index < ticks.length; index++) {
          expect(ticks[index] - ticks[index - 1], step);
        }
      }
    },
  );

  test('chart hit testing selects drawn markers and overlapping workouts', () {
    final dates = [
      DateTime.utc(2025, 1, 1),
      DateTime.utc(2025, 1, 2),
      DateTime.utc(2025, 1, 3),
      DateTime.utc(2025, 1, 3),
    ];
    final positions = progressChartPositions(
      [2, null, 3, 3],
      dates,
      const Size(300, 164),
    );
    expect(positions[1], isNull);
    expect(progressChartHitIndices(positions, positions[3]!), [2, 3]);
    expect(progressChartHitIndices(positions, positions[0]!), [0]);
    expect(progressChartHitIndices(positions, const Offset(0, 0)), isEmpty);
  });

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
      session('b', 2, [
        const WorkoutSet(
          id: '2',
          resistanceMode: ResistanceMode.externalWeight,
          repetitions: 10,
        ),
      ]),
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
      expect(result.points.single.totalRepetitionsLabel, '0');
      expect(result.points.single.sets.map((set) => set.id), ['1', '2']);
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
