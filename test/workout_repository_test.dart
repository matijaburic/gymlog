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
  test(
    'draft completion marks persist by identity and never alter actual history',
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
      await controller.replaceExercises([squat.id]);
      controller.editCompact(squat.id, '50');
      controller.editCompact(squat.id, '5,5', repetitionIndex: 0);
      controller.editCompact(squat.id, '8', repetitionIndex: 2);
      final initial = container.read(workoutProvider).draft!;
      final ids = initial.session.exercises.single.sets
          .map((set) => set.id)
          .toList();
      expect(initial.completedSetIds, isEmpty);
      controller.toggleSetCompletion(squat.id, ids[0]);
      expect(container.read(workoutProvider).draft!.completedSetIds, {ids[0]});
      controller.toggleExerciseCompletion(squat.id);
      expect(
        container.read(workoutProvider).draft!.completedSetIds,
        ids.toSet(),
      );
      await Future<void>.delayed(Duration.zero);
      final reopened = LocalWorkoutRepository(store: store);
      final loaded = (await reopened.loadDraft()).draft!;
      expect(loaded.completedSetIds, ids.toSet());
      expect(loaded.session.toMap(), initial.session.toMap());
      final legacy = WorkoutDraft.fromMap(
        {...loaded.toMap()}..remove('completedSetIds'),
      );
      expect(legacy.completedSetIds, isEmpty);
      controller.editCompact(squat.id, '', repetitionIndex: 0);
      expect(container.read(workoutProvider).draft!.completedSetIds, {ids[1]});
      controller.editCompact(squat.id, 'invalid', repetitionIndex: 2);
      expect(container.read(workoutProvider).draft!.completedSetIds, isEmpty);
      controller.toggleExerciseCompletion(squat.id);
      expect(container.read(workoutProvider).draft!.completedSetIds, isEmpty);
      controller.editCompact(squat.id, '8,5', repetitionIndex: 2);
      expect(container.read(workoutProvider).draft!.completedSetIds, isEmpty);
      controller.toggleExerciseCompletion(squat.id);
      controller.toggleExerciseCompletion(squat.id);
      expect(container.read(workoutProvider).draft!.completedSetIds, isEmpty);
      await controller.finish();
      final history = (await reopened.loadHistory()).single;
      expect(history.exercises.single.sets.single.repetitions, 8.5);
      expect(history.toMap().containsKey('completedSetIds'), isFalse);
      expect((await reopened.loadDraft()).draft, isNull);
    },
  );

  test('local marks restore advanced sets, prune invalid and unknown IDs', () {
    final sets = [
      for (var i = 0; i < 8; i++)
        WorkoutSet(id: 'interval-$i', durationSeconds: 30, cadenceRpm: 90.5),
      const WorkoutSet(id: 'blank'),
    ];
    final draft = WorkoutDraft(
      WorkoutSession(
        id: 'draft',
        startedAt: DateTime.utc(2027),
        exercises: [entry('air-bike', sets)],
      ),
      completedSetIds: [...sets.map((set) => set.id), 'unknown'],
      inputs: {
        'interval-1': {SetField.duration.key: 'bad'},
      },
    );
    expect(draft.completedSetIds, {
      'interval-0',
      for (var i = 2; i < 8; i++) 'interval-$i',
    });
    final restored = WorkoutDraft.fromMap(draft.toMap());
    expect(restored.completedSetIds, draft.completedSetIds);
    expect(restored.session.toMap(), draft.session.toMap());
    final edited = restored.withExercises([
      entry('air-bike', sets.skip(4).toList()),
    ]);
    expect(edited.completedSetIds, {for (var i = 4; i < 8; i++) 'interval-$i'});
    expect(edited.withExercises([]).completedSetIds, isEmpty);
  });

  test(
    'discard uses exact draft CAS, preserves all completed records',
    () async {
      final store = MemoryWorkoutStore();
      final repository = LocalWorkoutRepository(store: store);
      store.completionState = WorkoutSyncState.pending;
      store.seed(
        record('history', DateTime.utc(2026), [
          entry(squat.id, [const WorkoutSet(id: 'old', repetitions: 7.5)]),
        ]),
      );
      final history = await store.readRecords();
      final started = await repository.start(await repository.loadDraft());
      final modified = await repository.save(
        started,
        started.draft!.withExercises([
          entry(squat.id, [const WorkoutSet(id: 'new', repetitions: 4.5)]),
        ]),
      );
      await expectLater(
        repository.discard(started),
        throwsA(isA<StaleWorkout>()),
      );
      expect(
        (await repository.loadDraft()).draft!.session.id,
        modified.draft!.session.id,
      );
      await repository.discard(modified);
      expect((await repository.loadDraft()).draft, isNull);
      expect(await store.readRecords(), history);
      final replacement = await repository.start(await repository.loadDraft());
      await expectLater(
        repository.discard(modified),
        throwsA(isA<StaleWorkout>()),
      );
      expect(
        (await repository.loadDraft()).draft!.session.id,
        replacement.draft!.session.id,
      );
      expect(await store.readRecords(), history);
    },
  );

  test('advanced sets persist through restart, finish and prefill without losing fields', () async {
    final store = MemoryWorkoutStore();
    final repository = LocalWorkoutRepository(store: store);
    final started = await repository.start(await repository.loadDraft());
    const sets = [
      WorkoutSet(
        id: 'a',
        weightKg: 48,
        durationSeconds: 35,
        carryKettlebellCount: 2,
        carryLaterality: CarryLaterality.bilateral,
        carryPosition: CarryPosition.overhead,
      ),
      WorkoutSet(
        id: 'b',
        weightKg: 24,
        distanceMeters: 10,
        carryKettlebellCount: 1,
        carryLaterality: CarryLaterality.unilateral,
        carryPosition: CarryPosition.sides,
      ),
      WorkoutSet(
        id: 'c',
        durationSeconds: 15,
        cadenceRpm: 100.5,
        restSeconds: 0,
      ),
    ];
    final saved = await repository.save(
      started,
      started.draft!.withExercises([entry(squat.id, sets)]),
    );
    final reopened = LocalWorkoutRepository(store: store);
    final draft = (await reopened.loadDraft()).draft!;
    expect(draft.canFinish, isTrue);
    expect(draft.compactFor(draft.session.exercises.single), isNull);
    expect(
      draft.session.exercises.single.sets.map((set) => set.toMap()),
      sets.map((set) => set.toMap()),
    );
    await reopened.finish(saved);
    expect(
      (await reopened.loadHistory()).single.exercises.single.sets.map(
        (set) => set.toMap(),
      ),
      sets.map((set) => set.toMap()),
    );
    final prefilled = (await reopened.prefill([squat])).single.sets;
    for (final (index, set) in prefilled.indexed) {
      expect(set.id, isNot(sets[index].id));
      expect({...set.toMap(), 'id': sets[index].id}, sets[index].toMap());
    }
    expect(
      hasMeasurement(
        const WorkoutSet(id: 'config-only', carryKettlebellCount: 2),
      ),
      isFalse,
    );
    expect(
      hasMeasurement(const WorkoutSet(id: 'actual', restSeconds: 0)),
      isTrue,
    );
  });

  test('Decimal input preserves null, explicit zero and invalid text', () {
    expect(parseMeasurement(SetField.weight, ' 12,5 ').value, 12.5);
    expect(parseMeasurement(SetField.weight, '12.5').value, 12.5);
    expect(parseMeasurement(SetField.weight, ',5').value, .5);
    expect(parseMeasurement(SetField.weight, '12,').valid, isFalse);
    expect(parseMeasurement(SetField.weight, '-1').valid, isFalse);
    expect(parseMeasurement(SetField.weight, 'Infinity').valid, isFalse);
    expect(parseMeasurement(SetField.repetitions, '1.2').value, 1.2);
    expect(parseMeasurement(SetField.repetitions, '').value, isNull);
    expect(parseMeasurement(SetField.repetitions, '0').value, 0);
    expect(parseMeasurement(SetField.weight, '0,0').value, 0);
    expect(
      parseMeasurement(SetField.weight, formatMeasurement(1e-8)).value,
      1e-8,
    );
  });

  test(
    'Fractional input accepts both separators without silently rounding',
    () {
      final values = <String, num>{
        '4,5': 4.5,
        '7.5': 7.5,
        ',5': .5,
        '.5': .5,
        '004.500': 4.5,
        '04,000': 4,
        '0.0': 0,
        '0': 0,
        '0,125': .125,
        '0.1': .1,
        '9007199254740991': 9007199254740991,
      };
      for (final entry in values.entries) {
        final result = parseMeasurement(SetField.repetitions, entry.key);
        expect(result.valid, isTrue, reason: entry.key);
        expect(result.value, entry.value, reason: entry.key);
        expect(
          parseMeasurement(
            SetField.repetitions,
            formatMeasurement(result.value!),
          ).value,
          entry.value,
        );
      }
      expect(formatMeasurement(4.0), '4');
      expect(formatMeasurement(4.5), '4,5');
      expect(parseMeasurement(SetField.repetitions, '4,000').value, isA<int>());
      for (final input in [
        '4,',
        '4.',
        '-0.5',
        '4,5.1',
        'NaN',
        'Infinity',
        '1e2',
        '9007199254740992',
        '9007199254740990.5',
        '4.0000000000000001',
        '0.${'0' * 340}1',
      ]) {
        expect(
          parseMeasurement(SetField.repetitions, input).valid,
          isFalse,
          reason: input,
        );
      }
    },
  );

  test(
    'Fractional and integer sets persist through draft, finish and prefill',
    () async {
      final store = MemoryWorkoutStore();
      final repository = LocalWorkoutRepository(store: store);
      final started = await repository.start(await repository.loadDraft());
      final saved = await repository.save(
        started,
        started.draft!.withExercises([
          entry(squat.id, [
            const WorkoutSet(id: 'a', repetitions: 4.5, weightKg: 20),
            const WorkoutSet(id: 'b', repetitions: 7, weightKg: 20),
            const WorkoutSet(id: 'c', repetitions: 0, weightKg: 20),
            const WorkoutSet(id: 'd', weightKg: 20),
          ]),
        ]),
      );
      final reloaded = LocalWorkoutRepository(store: store);
      final draft = (await reloaded.loadDraft()).draft!;
      expect(
        draft.session.exercises.single.sets.map((set) => set.repetitions),
        [4.5, 7, 0, null],
      );
      expect(
        draft.textFor(
          draft.session.exercises.single.sets[0],
          SetField.repetitions,
        ),
        '4,5',
      );
      await reloaded.finish(saved);
      expect(
        (await reloaded.loadHistory()).single.exercises.single.sets.map(
          (set) => set.repetitions,
        ),
        [4.5, 7, 0, null],
      );
      final prefill = (await reloaded.prefill([squat])).single;
      expect(prefill.sets.map((set) => set.repetitions), [4.5, 7, 0, null]);
      expect(prefill.sets.map((set) => set.id), isNot(contains('a')));
    },
  );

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
      expect((await repository.prefill([squat])).single.sets, isEmpty);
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
      expect(prefilled.sets, isEmpty);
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
    'One to four boxes commit only recorded sets with shared kilograms',
    () async {
      for (var count = 1; count <= CompactExerciseInput.slotCount; count++) {
        final repository = LocalWorkoutRepository(store: MemoryWorkoutStore());
        final container = ProviderContainer(
          overrides: [
            workoutRepositoryProvider.overrideWithValue(repository),
            exerciseCatalogProvider.overrideWithValue([squat]),
          ],
        );
        try {
          final controller = container.read(workoutProvider.notifier);
          await Future<void>.delayed(Duration.zero);
          await controller.start();
          await controller.replaceExercises([squat.id]);
          controller.editCompact(squat.id, '15,25');
          await Future<void>.delayed(Duration.zero);
          final draft = (await repository.loadDraft()).draft!;
          expect(draft.session.exercises.single.sets, isEmpty);
          expect(
            draft.compactFor(draft.session.exercises.single)!.weight,
            '15,25',
          );

          for (var index = count - 1; index >= 0; index--) {
            controller.editCompact(squat.id, '$index', repetitionIndex: index);
          }
          await controller.finish();
          final sets =
              (await repository.loadHistory()).single.exercises.single.sets;
          expect(
            sets.map((set) => set.repetitions),
            List.generate(count, (i) => i),
          );
          expect(sets.map((set) => set.weightKg), List.filled(count, 15.25));
          expect((await repository.loadDraft()).draft, isNull);
        } finally {
          container.dispose();
        }
      }
    },
  );

  test(
    'Complex prefills and older drafts keep every ordered set in details',
    () async {
      final store = MemoryWorkoutStore();
      final repository = LocalWorkoutRepository(store: store);
      final started = await repository.start(await repository.loadDraft());
      final compatibleSets = [
        const WorkoutSet(id: 'e0', weightKg: 12, repetitions: 6),
        const WorkoutSet(id: 'e1', weightKg: 14, repetitions: 5),
        const WorkoutSet(id: 'e2', durationSeconds: 20, speedKmh: 0),
      ];
      final sameWeight = [
        for (var i = 0; i < 5; i++)
          WorkoutSet(id: 's$i', weightKg: 12, repetitions: i),
      ];
      final cases = [
        compatibleSets.take(2).toList(),
        [compatibleSets.last],
        sameWeight,
      ];
      for (final (index, sets) in cases.indexed) {
        store.seed(
          record('prefill-$index', DateTime.utc(2025, 1, index + 1), [
            entry(squat.id, sets),
          ]),
        );
        final prefilled = (await repository.prefill([squat])).single;
        final draft = started.draft!.withExercises([prefilled]);
        expect(draft.compactFor(prefilled), isNull);
        expect(draft.canFinish, isTrue);
        expect(prefilled.sets.map((set) => set.toMap()), [
          for (final (position, set) in sets.indexed)
            {...set.toMap(), 'id': prefilled.sets[position].id},
        ]);
      }

      final legacy = started.draft!.withExercises([
        entry(squat.id, [
          ...compatibleSets,
          const WorkoutSet(id: 'legacy-blank'),
        ]),
      ]);
      final restored = WorkoutDraft.fromMap(legacy.toMap());
      expect(restored.session.exercises.single.sets.map((set) => set.id), [
        'e0',
        'e1',
        'e2',
        'legacy-blank',
      ]);
      expect(restored.compactFor(restored.session.exercises.single), isNull);
      expect(restored.canFinish, isFalse);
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
      controller.addSet(squat.id);
      await Future<void>.delayed(Duration.zero);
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
