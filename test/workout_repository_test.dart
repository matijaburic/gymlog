import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/workout/exercise.dart';
import 'package:gymlog/features/workout/exercise_catalog.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/workout_controller.dart';
import 'package:gymlog/features/workout/workout_draft.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_session.dart';

import 'support/memory_workout_store.dart';

const squat = Exercise(
  id: 'squat',
  name: 'Čučanj',
  muscleGroup: MuscleGroup.legs,
  type: ExerciseType.strength,
);

WorkoutExercise entry(String id, List<WorkoutSet> sets) => WorkoutExercise(
  exerciseId: id,
  exerciseName: 'Saved exercise name',
  sets: sets,
  notes: 'Synthetic exercise notes',
);

WorkoutSession record(
  String id,
  DateTime completed,
  List<WorkoutExercise> entries,
) => WorkoutSession(
  id: id,
  startedAt: completed.subtract(const Duration(minutes: 5)),
  completedAt: completed,
  exercises: entries,
  notes: 'Synthetic session notes',
);

void main() {
  test('Decimal input preserves null, explicit zero and invalid text', () {
    expect(parseMeasurement(SetField.weight, ' 12,5 ').value, 12.5);
    expect(parseMeasurement(SetField.weight, '12.5').value, 12.5);
    expect(parseMeasurement(SetField.weight, ',5').value, .5);
    expect(parseMeasurement(SetField.weight, '12,').valid, isFalse);
    expect(parseMeasurement(SetField.weight, '-1').valid, isFalse);
    expect(parseMeasurement(SetField.weight, 'Infinity').valid, isFalse);
    expect(parseMeasurement(SetField.repetitions, '1.2').valid, isFalse);
    expect(parseMeasurement(SetField.repetitions, '').value, isNull);
    expect(parseMeasurement(SetField.repetitions, '0').value, 0);
    expect(parseMeasurement(SetField.weight, '0,0').value, 0);
    expect(
      parseMeasurement(SetField.weight, formatMeasurement(1e-8)).value,
      1e-8,
    );
  });

  test(
    'Prefill uses the newest exact ID, stable tie and all ordered entries',
    () async {
      final store = MemoryWorkoutStore();
      final repository = LocalWorkoutRepository(store: store);
      final later = DateTime.utc(2025, 1, 2);
      const first = WorkoutSet(
        id: 'old-first',
        weightKg: 0,
        resistanceMode: ResistanceMode.assisted,
        assistanceKg: 4.5,
      );
      const second = WorkoutSet(
        id: 'old-second',
        repetitions: 0,
        resistanceBand: 'x',
        durationSeconds: 20,
        distanceMeters: 80.25,
        speedKmh: 0,
        averageHeartRateBpm: 120,
        energyKcal: 9.5,
      );
      store.seed(
        record('a', later, [
          entry(squat.id, [second]),
        ]),
      );
      store.seed(
        record('z', later, [
          entry(squat.id, [first]),
          entry('other-exercise', [second]),
          entry(squat.id, [second]),
        ]),
      );
      store.seed(
        record('newest', later.add(const Duration(days: 1)), [
          entry('SQUAT', [second]),
        ]),
      );

      final added = (await repository.prefill([squat])).single;
      expect(added.exerciseName, squat.name);
      expect(added.notes, isNull);
      expect(added.sets, hasLength(2));
      expect(added.sets.map((set) => set.id).toSet(), hasLength(2));
      expect(added.sets.first.id, isNot(first.id));
      expect(added.sets.last.id, isNot(second.id));
      expect(added.sets.first.toMap(), {
        ...first.toMap(),
        'id': added.sets.first.id,
      });
      expect(added.sets.last.toMap(), {
        ...second.toMap(),
        'id': added.sets.last.id,
      });
      final history = await repository.loadHistory();
      expect(history.map((s) => s.id), ['newest', 'z', 'a']);
      expect(history[1].notes, 'Synthetic session notes');
      expect(history[1].exercises.first.notes, 'Synthetic exercise notes');

      store.seed(
        record('empty', later.add(const Duration(days: 2)), [
          entry(squat.id, []),
        ]),
      );
      final blank = (await repository.prefill([squat])).single.sets.single;
      expect(hasMeasurement(blank), isFalse);
      store.failHistory = true;
      await expectLater(repository.prefill([squat]), throwsStateError);
    },
  );

  test(
    'Finish validates the stored draft, commits once and rejects stale edits',
    () async {
      final store = MemoryWorkoutStore();
      final clock = DateTime.utc(2025, 5, 1, 12, 30, 0, 123, 456);
      final a = LocalWorkoutRepository(store: store, clock: () => clock);
      final b = LocalWorkoutRepository(store: store);
      final empty = await a.loadDraft();
      final otherEmpty = await b.loadDraft();
      final start = await a.start(empty);
      await expectLater(b.start(otherEmpty), throwsA(isA<StaleWorkout>()));
      final draft = start.draft!;
      expect(draft.session.startedAt.microsecond, 0);
      expect(draft.session.startedAt.isUtc, isTrue);

      final prefilled = (await a.prefill([squat])).single;
      expect(hasMeasurement(prefilled.sets.single), isFalse);
      final incomplete = await a.save(start, draft.withExercises([prefilled]));
      await expectLater(a.finish(incomplete), throwsA(isA<InvalidWorkout>()));

      final ready = await a.save(
        incomplete,
        draft.withExercises([
          entry(squat.id, [
            const WorkoutSet(id: 'zero', repetitions: 0),
            const WorkoutSet(id: 'compatible', durationSeconds: 12),
          ]),
        ]),
      );
      final tab = await b.loadDraft();
      store.failWrites = true;
      await expectLater(a.finish(ready), throwsStateError);
      expect((await a.loadDraft()).draft!.session.id, draft.session.id);
      expect(await a.loadHistory(), isEmpty);
      store.failWrites = false;

      final outcomes = await Future.wait([
        for (final (client, state) in [(a, ready), (b, tab)])
          client
              .finish(state)
              .then(
                (_) => true,
                onError: (Object error) {
                  expect(error, isA<StaleWorkout>());
                  return false;
                },
              ),
      ]);
      expect(outcomes.where((success) => success), hasLength(1));
      expect((await a.loadDraft()).draft, isNull);
      final completed = (await a.loadHistory()).single;
      expect(completed.id, draft.session.id);
      expect(completed.startedAt, draft.session.startedAt);
      expect(completed.completedAt!.isUtc, isTrue);
      expect(completed.exercises.single.sets.first.weightKg, isNull);
      expect(completed.exercises.single.sets.first.repetitions, 0);
      await expectLater(b.save(tab, tab.draft!), throwsA(isA<StaleWorkout>()));
      final next = await a.start(await a.loadDraft());
      expect(next.draft!.session.id, isNot(completed.id));
    },
  );

  test(
    'Queued input restores unfinished text and can retry a failed write',
    () async {
      final store = MemoryWorkoutStore();
      final repository = LocalWorkoutRepository(store: store);
      final container = ProviderContainer(
        overrides: [
          workoutRepositoryProvider.overrideWithValue(repository),
          exerciseCatalogProvider.overrideWithValue([squat]),
        ],
      );
      addTearDown(container.dispose);
      final controller = container.read(workoutProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      await controller.start();
      await controller.replaceExercises([squat.id, squat.id]);
      final exercise = container
          .read(workoutProvider)
          .draft!
          .session
          .exercises
          .single;
      final id = exercise.sets.single.id;
      final hold = store.holdWrites = Completer<void>();
      controller.editSet(squat.id, id, SetField.weight, '1');
      await Future<void>.delayed(Duration.zero);
      controller.editSet(squat.id, id, SetField.weight, '12,');
      final finish = controller.finish();
      hold.complete();
      await finish;
      final restored = (await repository.loadDraft()).draft!;
      expect(
        restored.textFor(
          restored.session.exercises.single.sets.single,
          SetField.weight,
        ),
        '12,',
      );
      expect(await repository.loadHistory(), isEmpty);
      expect(container.read(workoutProvider).showValidation, isTrue);

      store.failWrites = true;
      controller.editSet(squat.id, id, SetField.weight, '12,5');
      await Future<void>.delayed(Duration.zero);
      expect(container.read(workoutProvider).failure, WorkoutFailure.storage);
      expect(
        container
            .read(workoutProvider)
            .draft!
            .session
            .exercises
            .single
            .sets
            .single
            .weightKg,
        12.5,
      );
      expect(
        (await repository.loadDraft())
            .draft!
            .session
            .exercises
            .single
            .sets
            .single
            .weightKg,
        isNull,
      );
      store.failWrites = false;
      await controller.retry();
      await controller.finish();
      expect(
        (await repository.loadHistory())
            .single
            .exercises
            .single
            .sets
            .single
            .weightKg,
        12.5,
      );
    },
  );
}
