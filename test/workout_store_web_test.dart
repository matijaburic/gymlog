@TestOn('browser')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/health/health_record.dart';
import 'package:gymlog/features/programs/template_store.dart';
import 'package:gymlog/features/programs/program_store.dart';
import 'package:gymlog/features/programs/training_program.dart';
import 'package:gymlog/features/programs/workout_template.dart';
import 'package:gymlog/features/health/health_store.dart';
import 'package:gymlog/features/import/workout_import_plan.dart';
import 'package:gymlog/features/import/workout_notes.dart';
import 'package:gymlog/features/workout/exercise_catalog.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/storage/workout_store_codec.dart';
import 'package:gymlog/features/workout/storage/workout_store_web.dart';
import 'package:gymlog/features/workout/workout_draft.dart';
import 'package:gymlog/features/workout/workout_edit_intent.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_session.dart';
import 'package:web/web.dart';

const _dbName = 'gymlog-workouts';
const _scope = 'synthetic-A';
final _date = DateTime.utc(2025, 1, 1);

WorkoutSession _session(
  String id,
  num repetitions, {
  bool completed = true,
  bool advanced = false,
}) => WorkoutSession(
  id: id,
  startedAt: _date,
  completedAt: completed ? _date : null,
  exercises: [
    WorkoutExercise(
      exerciseId: 'bench-press',
      exerciseName: 'Synthetic bench',
      sets: [
        WorkoutSet(
          id: 's1',
          repetitions: repetitions,
          weightKg: 20,
          durationSeconds: advanced ? 30 : null,
          restSeconds: advanced ? 0 : null,
          cadenceRpm: advanced ? 95.5 : null,
        ),
      ],
    ),
  ],
);

Future<void> _deleteDatabase() {
  final done = Completer<void>();
  final request = window.indexedDB.deleteDatabase(_dbName);
  request.onsuccess = ((Event _) => done.complete()).toJS;
  request.onerror = ((Event _) => done.completeError(
    StateError('delete failed'),
  )).toJS;
  request.onblocked = ((Event _) => done.completeError(
    StateError('delete blocked'),
  )).toJS;
  return done.future;
}

Future<IDBDatabase> _seed(int version, void Function(IDBDatabase) upgrade) {
  final done = Completer<IDBDatabase>();
  final request = window.indexedDB.open(_dbName, version);
  request.onupgradeneeded = ((IDBVersionChangeEvent _) {
    try {
      upgrade(request.result as IDBDatabase);
    } catch (error) {
      request.transaction!.abort();
    }
  }).toJS;
  request.onsuccess = ((Event _) => done.complete(
    request.result as IDBDatabase,
  )).toJS;
  request.onerror = ((Event _) => done.completeError(
    StateError('seed failed'),
  )).toJS;
  return done.future;
}

Future<String?> _oldReaderError(int version) {
  final result = Completer<String?>();
  final request = window.indexedDB.open(_dbName, version);
  request.onsuccess = ((Event _) {
    (request.result as IDBDatabase).close();
    result.complete(null);
  }).toJS;
  request.onerror = ((Event _) => result.complete(request.error?.name)).toJS;
  return result.future;
}

void main() {
  setUp(_deleteDatabase);
  tearDown(_deleteDatabase);

  test('real IndexedDB keeps a template snapshot separate and compare-and-saves edits', () async {
    final memory = createWorkoutStore(
      templateStorageKey('firebase', 'synthetic', 'A'),
    );
    final other = createWorkoutStore(
      templateStorageKey('firebase', 'synthetic', 'B'),
    );
    final library = TemplateStore(memory, () {});
    final plan = WorkoutTemplate(
      id: 'template',
      name: 'Synthetic',
      exercises: [
        WorkoutExercise(
          exerciseId: 'bench-press',
          exerciseName: 'Bench press',
          sets: const [
            WorkoutSet(id: 'target', repetitions: 7.5, weightKg: 20),
          ],
        ),
      ],
    );
    await library.save(plan);
    expect(await TemplateStore(other, () {}).read(), isEmpty);
    final first = TemplateStore(
      createWorkoutStore(templateStorageKey('firebase', 'synthetic', 'A')),
      () {},
    );
    expect(
      (await first.read()).single.exercises.single.sets.single.repetitions,
      7.5,
    );
    await first.save(plan.copy(name: 'Changed'), expected: plan);
    await expectLater(
      library.save(plan.copy(name: 'Stale'), expected: plan),
      throwsA(isA<StaleWorkout>()),
    );
    await expectLater(
      library.requireCurrent(plan),
      throwsA(isA<StaleWorkout>()),
    );
    final revised = plan.copy(name: 'Changed');
    await first.requireCurrent(revised);
    await first.save(revised.copy(archived: true), expected: revised);
    await expectLater(
      library.requireCurrent(revised),
      throwsA(isA<StaleWorkout>()),
    );
    await first.save(revised, expected: revised.copy(archived: true));
    await library.requireCurrent(revised);
    final workouts = createWorkoutStore('synthetic-A');
    final repository = LocalWorkoutRepository(store: workouts);
    await repository.startFromTemplate(await repository.loadDraft(), revised);
    final restored = (await LocalWorkoutRepository(
      store: createWorkoutStore('synthetic-A'),
    ).loadDraft()).draft!;
    expect(restored.plannedTemplate!.name, 'Changed');
    expect(restored.session.exercises.single.sets, isEmpty);
    expect(restored.canFinish, isFalse);
    expect(await repository.loadHistory(), isEmpty);
  });

  test(
    'IndexedDB assigned draft transaction rejects recovered reserved row',
    () async {
      final first = createWorkoutStore('reserved-test');
      final second = createWorkoutStore('reserved-test');
      final expected = await first.readDraft();
      expect((await first.readRecords()).containsKey('reserved'), isFalse);
      const marker = (
        payload: null,
        state: WorkoutSyncState.deleted,
        issue: null,
      );
      await second.applyRecords({'reserved': (expected: null, next: marker)});
      await expectLater(
        first.write(
          expected: expected,
          id: 'reserved',
          draft: 'synthetic',
          requireUnusedRecordId: 'reserved',
        ),
        throwsA(isA<StaleWorkout>()),
      );
      expect(await first.readDraft(), expected);
      expect((await first.readRecords())['reserved'], marker);
      await first.write(
        expected: expected,
        id: 'fresh',
        draft: 'synthetic',
        requireUnusedRecordId: 'fresh',
      );
      expect((await first.readDraft()).id, 'fresh');
    },
  );

  test('real IndexedDB preserves immutable assigned days and client isolation after reopening', () async {
    final libKey = programsKey('firebase', 'synthetic', 'coach');
    final aKey = assignmentsKey('firebase', 'synthetic', 'coach', 'A');
    final bKey = assignmentsKey('firebase', 'synthetic', 'coach', 'B');
    ProgramStore store(String key, String client) => ProgramStore(
      createWorkoutStore(libKey),
      createWorkoutStore(key),
      trainerUid: 'coach',
      clientId: client,
      check: () {},
    );
    final library = store(aKey, 'A');
    final template = WorkoutTemplate(
      id: 'template',
      name: 'Plan',
      exercises: [
        WorkoutExercise(
          exerciseId: 'bench-press',
          exerciseName: 'Bench press',
          sets: const [WorkoutSet(id: 'planned', repetitions: 7.5)],
        ),
      ],
    );
    final program = TrainingProgram(
      id: 'program',
      name: 'Synthetic',
      days: [ProgramDay(id: 'day', name: 'Day one', plan: template)],
    );
    await library.save(program);
    final assignment = await library.assign(program);
    await library.save(
      TrainingProgram(id: 'program', name: 'Updated', days: program.days),
      expected: program,
    );
    final reopened = store(aKey, 'A');
    expect((await reopened.assignments()).single.program.name, 'Synthetic');
    expect(
      (await reopened.assignments()).single.workoutIds,
      assignment.workoutIds,
    );
    expect(await store(bKey, 'B').assignments(), isEmpty);
    expect((await reopened.programs()).single.name, 'Updated');
  });

  // This suite is explicitly run in Chrome by the existing manual Web CI.
  test(
    'Chrome agrees with the native canonical import fingerprint fixture',
    () {
      final rows = parseWorkoutNotes(
        '2020-10-14\nBench press 40x8;7.5',
        predefinedExercises,
        commaMode: ImportCommaMode.setSeparator,
      );
      expect(
        WorkoutImportPlan.fromRows(rows).sessions.single.id,
        '5b890605b933e0f3d4be42a5c717949b',
      );
    },
  );

  test(
    'real IndexedDB rejects a stale scoped import snapshot in one transaction',
    () async {
      final a = createWorkoutStore('synthetic-A');
      final b = createWorkoutStore('synthetic-A');
      final other = createWorkoutStore('synthetic-B');
      final aSnapshot = await a.readRecords();
      final bSnapshot = await b.readRecords();
      Map<String, WorkoutChange> batch(String prefix, num reps) => {
        for (final suffix in ['1', '2'])
          '$prefix-$suffix': (
            expected: null,
            next: (
              payload: jsonEncode(_session('$prefix-$suffix', reps).toMap()),
              state: WorkoutSyncState.pending,
              issue: null,
            ),
          ),
      };
      final aBatch = batch('A', 8);
      final bBatch = batch('B', 9);
      final results = await Future.wait([
        a.applyRecords(aBatch, expectedSnapshot: aSnapshot),
        b.applyRecords(bBatch, expectedSnapshot: bSnapshot),
        // A distinct scoped store must not interfere with either snapshot.
        other.applyRecords(batch('other', 8), expectedSnapshot: {}),
      ]);
      expect(results.take(2), unorderedEquals([true, false]));
      expect(results.last, isTrue);
      final winner = results.first ? aBatch : bBatch;
      expect((await a.readRecords()).keys, unorderedEquals(winner.keys));
      expect(
        (await other.readRecords()).keys,
        unorderedEquals(['other-1', 'other-2']),
      );
    },
  );

  test('real IndexedDB keeps health records separate from workout and account scopes', () async {
    final a = createWorkoutStore('synthetic-A');
    final workout = _session('synthetic-workout', 4.5);
    await a.applyRecords({
      workout.id: (
        expected: null,
        next: (
          payload: jsonEncode(workout.toMap()),
          state: WorkoutSyncState.confirmed,
          issue: null,
        ),
      ),
    });
    final healthA = HealthStore(
      createWorkoutStore(healthStorageKey('firebase', 'synthetic', 'A')),
      signedIn: true,
      check: () {},
    );
    final healthB = HealthStore(
      createWorkoutStore(healthStorageKey('firebase', 'synthetic', 'B')),
      signedIn: true,
      check: () {},
    );
    final local = HealthStore(
      createWorkoutStore(healthStorageKey(null, null, null)),
      signedIn: false,
      check: () {},
    );
    final body = HealthRecord.body(
      id: 'a' * 32,
      date: '2025-01-03',
      weightKg: 81.25,
    );
    await healthA.save(body);
    expect((await healthA.read()).records.single.equivalent(body), isTrue);
    expect((await healthA.read()).pending, 1);
    expect((await healthB.read()).records, isEmpty);
    expect((await local.read()).records, isEmpty);
    final reopened = HealthStore(
      createWorkoutStore(healthStorageKey('firebase', 'synthetic', 'A')),
      signedIn: true,
      check: () {},
    );
    expect((await reopened.read()).records.single.equivalent(body), isTrue);
    expect(
      (await LocalWorkoutRepository(
        store: a,
      ).loadHistory()).single.exercises.single.sets.single.repetitions,
      4.5,
    );
  });

  test('real IndexedDB preserves revision intent, original bytes, active draft and account scope across reopen', () async {
    final session = _session('d' * 32, 7.5, advanced: true);
    final a = createWorkoutStore(_scope);
    final b = createWorkoutStore('synthetic-B');
    final initial = (
      payload: jsonEncode(session.toMap()),
      state: WorkoutSyncState.confirmed,
      issue: null as String?,
    );
    for (final store in [a, b]) {
      expect(
        await store.applyRecords({session.id: (expected: null, next: initial)}),
        isTrue,
      );
    }
    final repo = LocalWorkoutRepository(store: a);
    await repo.start(await repo.loadDraft());
    final active = await a.readDraft();
    final originalEntry = session.exercises.single;
    final draft = WorkoutDraft(
      WorkoutSession(
        id: session.id,
        startedAt: session.startedAt,
        exercises: [
          WorkoutExercise(
            exerciseId: originalEntry.exerciseId,
            exerciseName: originalEntry.exerciseName,
            sets: [
              WorkoutSet.fromMap({
                ...originalEntry.sets.single.toMap(),
                'repetitions': 8.25,
              }),
            ],
          ),
        ],
      ),
    );
    await repo.editCompleted(session, draft, sync: true, check: () {});
    final reopened = createWorkoutStore(_scope);
    final pending = (await reopened.readRecords())[session.id]!;
    expect(pending.state, WorkoutSyncState.editPending);
    final intent = WorkoutEditIntent.decode(
      jsonDecode(pending.payload!) as Map<String, Object?>,
    );
    expect(intent.basePayload, initial.payload);
    final revised = (await LocalWorkoutRepository(
      store: reopened,
    ).loadHistory()).single;
    expect(revised.editRevision, 1);
    expect(revised.originalWorkout!.toMap(), session.toMap());
    expect(revised.exercises.single.sets.single.repetitions, 8.25);
    expect(revised.exercises.single.sets.single.cadenceRpm, 95.5);
    expect(await reopened.readDraft(), active);
    expect(
      await LocalWorkoutRepository(store: b)
          .loadHistory()
          .then((rows) => rows.single.toMap()),
      session.toMap(),
    );
    expect(await _oldReaderError(5), 'VersionError');
    // A stale local CAS cannot overwrite the durable edit intent.
    expect(
      await reopened.applyRecords({
        session.id: (expected: initial, next: initial),
      }),
      isFalse,
    );
    expect((await reopened.readRecords())[session.id], pending);
  });

  test('real IndexedDB preserves deletion intent, marker and unrelated scope across reopen', () async {
    final session = _session('same-id', 7.5);
    final a = createWorkoutStore(_scope);
    final b = createWorkoutStore('synthetic-B');
    final original = (
      payload: jsonEncode(session.toMap()),
      state: WorkoutSyncState.confirmed,
      issue: null as String?,
    );
    for (final store in [a, b]) {
      expect(
        await store.applyRecords({
          session.id: (expected: null, next: original),
        }),
        isTrue,
      );
    }
    final repo = LocalWorkoutRepository(store: a);
    await repo.deleteCompleted(session, sync: true, check: () {});
    final reopened = createWorkoutStore(_scope);
    final pending = (await reopened.readRecords())[session.id]!;
    expect(pending.state, WorkoutSyncState.deletionPending);
    expect(pending.payload, original.payload);
    expect(
      await LocalWorkoutRepository(store: reopened).loadHistory(),
      isEmpty,
    );
    expect(await LocalWorkoutRepository(store: reopened).pendingDeletions(), 1);
    expect(
      await reopened.applyRecords({
        session.id: (
          expected: pending,
          next: (payload: null, state: WorkoutSyncState.deleted, issue: null),
        ),
      }),
      isTrue,
    );
    final again = createWorkoutStore(_scope);
    expect((await again.readRecords())[session.id]!.payload, isNull);
    expect(
      (await again.readRecords())[session.id]!.state,
      WorkoutSyncState.deleted,
    );
    expect(await LocalWorkoutRepository(store: again).loadHistory(), isEmpty);
    expect(
      (await LocalWorkoutRepository(store: b).loadHistory()).single.toMap(),
      session.toMap(),
    );
    expect(await _oldReaderError(4), 'VersionError');
  });

  test(
    'real IndexedDB preserves quarantined bytes without exposing history',
    () async {
      final store = createWorkoutStore(_scope);
      const bad = (
        payload: 'malformed-original-bytes',
        state: WorkoutSyncState.conflict,
        issue: 'remote-invalid',
      );
      const quarantine = (
        payload: 'malformed-original-bytes',
        state: WorkoutSyncState.deletedQuarantined,
        issue: 'deleted-quarantine',
      );
      expect(
        await store.applyRecords({'conflict': (expected: null, next: bad)}),
        isTrue,
      );
      expect(
        await store.applyRecords({
          'conflict': (expected: bad, next: quarantine),
        }),
        isTrue,
      );
      final reopened = createWorkoutStore(_scope);
      expect((await reopened.readRecords())['conflict'], quarantine);
      final repo = LocalWorkoutRepository(store: reopened);
      expect(await repo.loadHistory(), isEmpty);
      expect(await repo.loadReferenceHistory(), isEmpty);
      expect(await repo.pendingDeletions(), 0);
    },
  );

  for (final oldVersion in [2, 3, 4, 5]) {
    test(
      'real IndexedDB version $oldVersion to 6 preserves draft, bytes, scope and admission',
      () async {
        final integer = _session('old-completed', oldVersion == 2 ? 4 : 4.5);
        final oldPayload = jsonEncode(integer.toMap());
        final oldRecord = encodeStoredWorkout((
          payload: oldPayload,
          state: WorkoutSyncState.confirmed,
          issue: null,
        ));
        final draft = WorkoutDraft(_session('old-draft', 7, completed: false));
        final draftPayload = jsonEncode(draft.toMap());
        final db = await _seed(oldVersion, (database) {
          final drafts = database.createObjectStore('scoped-draft');
          final rows = database.createObjectStore('scoped-completed');
          final admissions = database.createObjectStore('admission');
          drafts.put(
            jsonEncode({
              'revision': 8,
              'id': 'old-draft',
              'payload': draftPayload,
            }).toJS,
            _scope.toJS,
          );
          rows.put(
            jsonEncode([integer.id, oldRecord]).toJS,
            [_scope.toJS, integer.id.toJS].toJS,
          );
          rows.put(
            jsonEncode([integer.id, oldRecord]).toJS,
            ['synthetic-B'.toJS, integer.id.toJS].toJS,
          );
          admissions.put(true.toJS, _scope.toJS);
        });
        db.close();

        final store = createWorkoutStore(_scope);
        expect(await store.readDraft(), (
          revision: 8,
          id: 'old-draft',
          payload: draftPayload,
        ));
        expect((await store.readRecords())[integer.id]!.payload, oldPayload);
        expect(await store.readAdmission(), isTrue);
        expect(await _oldReaderError(2), 'VersionError');

        final repository = LocalWorkoutRepository(
          store: store,
          clock: () => _date,
        );
        final active = await repository.loadDraft();
        final changed = await repository.save(
          active,
          WorkoutDraft(
            _session('old-draft', 7.5, completed: false, advanced: true),
          ),
        );
        final reopened = LocalWorkoutRepository(
          store: createWorkoutStore(_scope),
          clock: () => _date,
        );
        expect(
          (await reopened.loadDraft())
              .draft!
              .session
              .exercises
              .single
              .sets
              .single
              .repetitions,
          7.5,
        );
        final restoredSet = (await reopened.loadDraft())
            .draft!
            .session
            .exercises
            .single
            .sets
            .single;
        expect(restoredSet.durationSeconds, 30);
        expect(restoredSet.restSeconds, 0);
        expect(restoredSet.cadenceRpm, 95.5);
        await reopened.finish(changed);
        final restored = await LocalWorkoutRepository(
          store: createWorkoutStore(_scope),
        ).loadHistory();
        expect(
          restored
              .map((s) => s.exercises.single.sets.single.repetitions)
              .toSet(),
          {oldVersion == 2 ? 4 : 4.5, 7.5},
        );
        expect((await store.readRecords())[integer.id]!.payload, oldPayload);
        expect(
          (await store.readRecords())['old-draft']!.state,
          WorkoutSyncState.pending,
        );
        expect((await createWorkoutStore('synthetic-B').readRecords()).keys, [
          integer.id,
        ]);
        expect(await _oldReaderError(2), 'VersionError');
        expect(await _oldReaderError(3), 'VersionError');
        expect(await _oldReaderError(4), 'VersionError');
      },
    );
  }

  test('real IndexedDB version 1 upgrades directly with legacy integer data intact', () async {
    final integer = _session('legacy-completed', 3);
    final legacyPayload = jsonEncode(integer.toMap());
    final draft = WorkoutDraft(_session('legacy-draft', 4, completed: false));
    final draftPayload = jsonEncode(draft.toMap());
    final db = await _seed(1, (database) {
      database
          .createObjectStore('draft')
          .put(
            jsonEncode({
              'revision': 2,
              'id': 'legacy-draft',
              'payload': draftPayload,
            }).toJS,
            'active'.toJS,
          );
      database
          .createObjectStore('completed')
          .put(legacyPayload.toJS, integer.id.toJS);
    });
    db.close();

    final store = createWorkoutStore();
    expect(await store.readDraft(), (
      revision: 2,
      id: 'legacy-draft',
      payload: draftPayload,
    ));
    final row = (await store.readRecords())[integer.id]!;
    expect(row.payload, legacyPayload);
    expect(row.state, WorkoutSyncState.local);
    expect(await _oldReaderError(1), 'VersionError');
    expect(await _oldReaderError(2), 'VersionError');
    expect(await _oldReaderError(3), 'VersionError');
    expect(await _oldReaderError(4), 'VersionError');
  });
}
