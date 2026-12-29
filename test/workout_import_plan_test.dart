import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/import/workout_import_plan.dart';
import 'package:gymlog/features/import/workout_notes.dart';
import 'package:gymlog/features/workout/exercise_catalog.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/workout_repository.dart';

import 'support/memory_workout_store.dart';

WorkoutImportPlan plan(String input) => WorkoutImportPlan.fromRows(
  parseWorkoutNotes(
    input,
    predefinedExercises,
    commaMode: ImportCommaMode.setSeparator,
  ),
);

const source =
    '2020-10-14\nBench press 40x8,7.5\n'
    'Bench press 45x6\nAir bike 3x30 s\n'
    '2020-10-16\nČučanj 50x8';

void main() {
  test(
    'plans unique sets and stable workout identities, preserving source',
    () {
      final candidate = plan(source);
      expect(candidate.sessions, hasLength(2));
      final first = candidate.sessions.first;
      expect(first.exercises, hasLength(2));
      expect(first.exercises.first.sets.map((set) => set.repetitions), [
        8,
        7.5,
        6,
      ]);
      expect(
        first.exercises
            .expand((exercise) => exercise.sets)
            .map((set) => set.id)
            .toSet(),
        hasLength(6),
      );
      expect(first.exercises.first.notes, contains('Izvor: Bench press 45x6'));
      expect(first.id, plan(source).sessions.first.id);
      expect(
        first.id,
        plan(source.replaceAll('Bench press', 'Ravni bench')).sessions.first.id,
      );
    },
  );

  test(
    'atomic insertion, idempotent retry, scope and draft preservation',
    () async {
      final personal = MemoryWorkoutStore();
      final client = MemoryWorkoutStore();
      final candidate = plan(source);
      final oldDraft = await client.readDraft();
      expect(
        await persistWorkoutImport(client, candidate, sync: true, check: () {}),
        2,
      );
      expect(await client.readDraft(), oldDraft);
      expect(await personal.readRecords(), isEmpty);
      expect(
        (await client.readRecords()).values.every(
          (row) => row.state == WorkoutSyncState.pending,
        ),
        isTrue,
      );
      expect(
        await persistWorkoutImport(client, candidate, sync: true, check: () {}),
        0,
      );
      expect(
        await LocalWorkoutRepository(store: client).loadHistory(),
        hasLength(2),
      );
    },
  );

  test(
    'conflicting date blocks entire import, no other day is written',
    () async {
      final store = MemoryWorkoutStore();
      final original = plan('2020-10-14\nBench press 60x8');
      await persistWorkoutImport(store, original, sync: false, check: () {});
      final before = await store.readRecords();
      await expectLater(
        persistWorkoutImport(store, plan(source), sync: false, check: () {}),
        throwsA(isA<WorkoutImportConflict>()),
      );
      expect(await store.readRecords(), before);
    },
  );

  test('deleted deterministic ID cannot be resurrected', () async {
    final store = MemoryWorkoutStore();
    final candidate = plan(source);
    await persistWorkoutImport(store, candidate, sync: false, check: () {});
    final id = candidate.sessions.first.id;
    final row = (await store.readRecords())[id];
    await store.applyRecords({
      id: (
        expected: row,
        next: (payload: null, issue: null, state: WorkoutSyncState.deleted),
      ),
    });
    await expectLater(
      persistWorkoutImport(store, candidate, sync: false, check: () {}),
      throwsA(isA<WorkoutImportConflict>()),
    );
    expect((await store.readRecords())[id]!.state, WorkoutSyncState.deleted);
  });

  test(
    'revocation before commit writes nothing and failed commit is recoverable',
    () async {
      final store = MemoryWorkoutStore();
      var checks = 0;
      await expectLater(
        persistWorkoutImport(
          store,
          plan(source),
          sync: true,
          check: () {
            if (++checks > 1) throw StateError('Scope closed');
          },
        ),
        throwsStateError,
      );
      expect(await store.readRecords(), isEmpty);
      store.failAcknowledgment = true;
      await expectLater(
        persistWorkoutImport(store, plan(source), sync: true, check: () {}),
        throwsStateError,
      );
      expect(await store.readRecords(), isEmpty);
      store.failAcknowledgment = false;
      expect(
        await persistWorkoutImport(
          store,
          plan(source),
          sync: true,
          check: () {},
        ),
        2,
      );
    },
  );
}
