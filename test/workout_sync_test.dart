import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/core/backend.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/sync/sync_backend.dart';
import 'package:gymlog/features/sync/workout_sync.dart';
import 'package:gymlog/features/sync/workout_wire.dart';
import 'package:gymlog/features/workout/exercise_catalog.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_session.dart';

import 'support/memory_workout_store.dart';

const _bench = 'bench-press';
final _time = DateTime.utc(2025, 1, 1);

String _id(int value) => value.toRadixString(16).padLeft(32, '0');

WorkoutSession _completed(
  int value, {
  DateTime? completed,
  num repetitions = 12,
}) => WorkoutSession(
  id: _id(value),
  startedAt: _time.subtract(const Duration(hours: 1)),
  completedAt: completed ?? _time,
  notes: 'Synthetic session',
  exercises: [_benchEntry(repetitions)],
);

WorkoutExercise _benchEntry(num repetitions) => WorkoutExercise(
  exerciseId: _bench,
  exerciseName: 'Old catalog display name',
  notes: 'Synthetic exercise',
  sets: [
    WorkoutSet(
      id: 'set-1',
      resistanceMode: ResistanceMode.externalWeight,
      weightKg: 60.25,
      repetitions: repetitions,
    ),
    const WorkoutSet(
      id: 'set-2',
      resistanceMode: ResistanceMode.assisted,
      weightKg: 55,
      assistanceKg: 2.5,
      resistanceBand: 'Light',
      repetitions: 0,
      durationSeconds: 30,
      distanceMeters: 20.25,
      speedKmh: 3.5,
      averageHeartRateBpm: 120,
      energyKcal: 9.5,
    ),
  ],
);

WorkoutSession _advanced(int value) => WorkoutSession(
  id: _id(value),
  startedAt: _time.subtract(const Duration(minutes: 5)),
  completedAt: _time,
  exercises: [
    WorkoutExercise(
      exerciseId: 'farmers-carry',
      exerciseName: 'Synthetic carry',
      sets: const [
        WorkoutSet(
          id: 'carry',
          weightKg: 48,
          durationSeconds: 30,
          carryKettlebellCount: 2,
          carryLaterality: CarryLaterality.bilateral,
          carryPosition: CarryPosition.overhead,
        ),
        WorkoutSet(id: 'carry-unknown', weightKg: 24, distanceMeters: 20.5),
      ],
    ),
    WorkoutExercise(
      exerciseId: 'air-bike',
      exerciseName: 'Synthetic cardio',
      sets: const [
        WorkoutSet(
          id: 'interval',
          durationSeconds: 15,
          restSeconds: 0,
          cadenceRpm: 90.5,
        ),
      ],
    ),
    WorkoutExercise(
      exerciseId: 'plyo',
      exerciseName: 'Synthetic jumps',
      sets: const [
        WorkoutSet(
          id: 'jump',
          repetitions: 4.5,
          jumpHeightCm: 30.5,
          boxHeightCm: 50,
        ),
      ],
    ),
    WorkoutExercise(
      exerciseId: 'mobility',
      exerciseName: 'Synthetic mobility',
      sets: const [WorkoutSet(id: 'notes', notes: 'Synthetic note')],
    ),
  ],
);

void main() {
  test(
    'wire round-trip keeps every measurement, position, ID, zero and null',
    () {
      final session = _completed(1);
      final wire = encodeWorkout(session, 'A');
      final decoded = decodeWorkout(wire, uid: 'A', id: session.id);
      expect(decoded.toMap(), session.toMap());
      expect(wire.keys, isNot(contains('compactInputs')));
      expect(
        equivalentWorkouts(
          decoded,
          decodeWorkout(
            Map.fromEntries(wire.entries.toList().reversed),
            uid: 'A',
            id: session.id,
          ),
        ),
        isTrue,
      );
      for (final broken in [
        {...wire, 'schemaVersion': 2},
        // JavaScript's single Number type cannot distinguish 1.0 from 1.
        // Firestore rules enforce server-side integer schemaVersion.
        if (!kIsWeb) {...wire, 'schemaVersion': 1.0},
        {...wire, 'schemaVersion': 1.5},
        {...wire, 'ownerUid': 'B'},
        {...wire, 'completedAtMs': -1},
        {...wire, 'notes': 'x' * 4097},
        {...wire, 'compactInputs': {}},
        {
          ...wire,
          'exerciseIds': <String>['wrong'],
        },
        {
          ...wire,
          'exercises': [
            {
              'exerciseId': _bench,
              'sets': [
                {'repetitions': -1},
              ],
            },
          ],
        },
      ]) {
        expect(
          () => decodeWorkout(broken, uid: 'A', id: session.id),
          throwsFormatException,
        );
      }
      final duplicated = session.toMap();
      final entries = duplicated['exercises']! as List<Map<String, Object?>>;
      final first = entries.first;
      final sets = first['sets']! as List<Map<String, Object?>>;
      first['sets'] = [sets.first, sets.first];
      expect(
        () => decodeWorkout(
          {...duplicated, 'schemaVersion': 1, 'ownerUid': 'A'},
          uid: 'A',
          id: session.id,
        ),
        throwsFormatException,
      );
    },
  );

  test('mixed schema wire round-trips exact fractions and canonical integer records', () {
    final old = _completed(1, repetitions: 4);
    final fractional = _completed(2, repetitions: 4.5);
    final integer = encodeWorkout(old, 'A');
    final decimal = encodeWorkout(fractional, 'A');
    expect(integer['schemaVersion'], integerWorkoutSchema);
    expect(decimal['schemaVersion'], fractionalWorkoutSchema);
    expect(
      encodeWorkout(_completed(3, repetitions: 4.0), 'A')['schemaVersion'],
      integerWorkoutSchema,
    );
    for (final (source, expected) in [(integer, old), (decimal, fractional)]) {
      final decoded = decodeWorkout(
        jsonDecode(jsonEncode(source)) as Map<String, Object?>,
        uid: 'A',
        id: expected.id,
      );
      expect(equivalentWorkouts(decoded, expected), isTrue);
    }
    expect(
      () => decodeWorkout(
        {...decimal, 'schemaVersion': 1},
        uid: 'A',
        id: fractional.id,
      ),
      throwsFormatException,
    );
    expect(
      () =>
          decodeWorkout({...integer, 'schemaVersion': 2}, uid: 'A', id: old.id),
      throwsFormatException,
    );
    expect(
      () => decodeWorkout(
        {...decimal, 'schemaVersion': 3},
        uid: 'A',
        id: fractional.id,
      ),
      throwsFormatException,
    );
    for (final invalid in [
      -.5,
      double.nan,
      double.infinity,
      9007199254740992,
    ]) {
      expect(
        () => encodeWorkout(_completed(4, repetitions: invalid), 'A'),
        throwsFormatException,
      );
    }
    expect(
      equivalentWorkouts(
        _completed(1, repetitions: 4),
        _completed(1, repetitions: 4.0),
      ),
      isTrue,
    );
    expect(
      equivalentWorkouts(
        _completed(1, repetitions: 4),
        _completed(1, repetitions: 4.5),
      ),
      isFalse,
    );
  });

  test('v3 accepts explicit advanced fields without changing v1 or v2', () {
    final advanced = _advanced(9);
    final wire = encodeWorkout(advanced, 'A');
    expect(wire['schemaVersion'], advancedWorkoutSchema);
    expect(
      equivalentWorkouts(
        decodeWorkout(wire, uid: 'A', id: advanced.id),
        advanced,
      ),
      isTrue,
    );
    expect(
      encodeWorkout(_completed(1), 'A')['schemaVersion'],
      integerWorkoutSchema,
    );
    expect(
      encodeWorkout(_completed(2, repetitions: 4.5), 'A')['schemaVersion'],
      fractionalWorkoutSchema,
    );
    for (final version in [integerWorkoutSchema, fractionalWorkoutSchema]) {
      expect(
        () => decodeWorkout(
          {...wire, 'schemaVersion': version},
          uid: 'A',
          id: advanced.id,
        ),
        throwsFormatException,
      );
    }
    for (final invalid in <Map<String, Object?>>[
      {'carryKettlebellCount': 3},
      {'carryKettlebellCount': 0},
      {'carryLaterality': 'unknown'},
      {'carryPosition': 'unknown'},
      {'restSeconds': -1},
      {'restSeconds': 1.5},
      {'cadenceRpm': -1},
      {'jumpHeightCm': double.infinity},
      {'boxHeightCm': null},
      {'notes': ''},
      {'notes': null},
      {'unrecognizedMeasurement': 1},
    ]) {
      final malformed = encodeWorkout(advanced, 'A');
      final exercises = malformed['exercises'] as List<Map<String, Object?>>;
      final sets = exercises.first['sets'] as List<Map<String, Object?>>;
      sets[0] = {...sets[0], ...invalid};
      expect(
        () => decodeWorkout(malformed, uid: 'A', id: advanced.id),
        throwsFormatException,
        reason: '$invalid',
      );
    }
  });

  test('advanced rollout requires both gates and preserves pending bytes, old readers and recovery', () async {
    final old = _completed(1, repetitions: 4);
    final advanced = _advanced(2);
    final store = _pendingStore()
      ..seed(old)
      ..seed(advanced);
    final original = (await store.readRecords())[advanced.id]!.payload;
    final auth = FakeAccounts()..uid = 'A';
    final remote = FakeRemote();
    final access = WorkoutAccess(store, uid: 'A');
    final sync = _sync(access, auth, remote);
    addTearDown(sync.dispose);
    await sync.request(reconcile: true);
    expect(sync.view.records[old.id], WorkoutSyncState.confirmed);
    expect(sync.view.deferredAdvanced, {advanced.id});
    expect(sync.view.deferredFractional, isEmpty);
    expect((await store.readRecords())[advanced.id]!.payload, original);
    remote.advancedEnabled = true;
    await sync.request(deliberate: true, reconcile: true);
    expect(sync.view.deferredAdvanced, {advanced.id});
    expect(remote.created, 1);
    remote.fractionalEnabled = true;
    await sync.request(deliberate: true, reconcile: true);
    expect(sync.view.deferredAdvanced, isEmpty);
    expect(sync.view.records[advanced.id], WorkoutSyncState.confirmed);
    expect((await store.readRecords())[advanced.id]!.payload, original);
    expect(remote.created, 2);
    remote.advancedEnabled = false;
    await sync.request(deliberate: true, reconcile: true);
    expect(remote.created, 2);
    final fresh = _pendingStore();
    final recovery = _sync(WorkoutAccess(fresh, uid: 'A'), auth, remote);
    addTearDown(recovery.dispose);
    remote.advancedReader = false;
    await recovery.request(reconcile: true);
    expect(recovery.view.recovery, RecoveryStatus.incomplete);
    remote.advancedReader = true;
    await recovery.request(deliberate: true, reconcile: true);
    expect(recovery.view.recovery, RecoveryStatus.restored);
    final recovered = (await LocalWorkoutRepository(
      store: fresh,
    ).loadHistory()).singleWhere((s) => s.id == advanced.id);
    expect(equivalentWorkouts(recovered, advanced), isTrue);
    expect(remote.created, 2);
  });

  test('disabled fractional rollout retains pending bytes, syncs integers, then recovers once', () async {
    final integer = _completed(1, repetitions: 4);
    final partial = _completed(2, repetitions: 7.5);
    final store = _pendingStore()
      ..seed(integer)
      ..seed(partial);
    final original = (await store.readRecords())[partial.id]!.payload;
    final auth = FakeAccounts()..uid = 'A';
    final remote = FakeRemote();
    final access = WorkoutAccess(store, uid: 'A');
    final first = _sync(access, auth, remote);
    await first.request(reconcile: true);
    expect(first.view.deferredFractional, {partial.id});
    expect(first.view.records[integer.id], WorkoutSyncState.confirmed);
    expect(first.view.records[partial.id], WorkoutSyncState.pending);
    expect((await store.readRecords())[partial.id]!.payload, original);
    expect(remote.created, 1);
    first.dispose();

    remote.fractionalEnabled = true;
    final restarted = _sync(access, auth, remote);
    addTearDown(restarted.dispose);
    await restarted.request(reconcile: true);
    expect(restarted.view.deferredFractional, isEmpty);
    expect(restarted.view.records[partial.id], WorkoutSyncState.confirmed);
    expect((await store.readRecords())[partial.id]!.payload, original);
    expect(remote.created, 2);
    await restarted.request(deliberate: true, reconcile: true);
    expect(remote.created, 2);

    // A separate upgraded device restores both schema versions with exact
    // values. No upload or duplication is needed to reconstruct history.
    final fresh = _pendingStore();
    final recovery = _sync(WorkoutAccess(fresh, uid: 'A'), auth, remote);
    addTearDown(recovery.dispose);
    await recovery.request(reconcile: true);
    expect(recovery.view.recovery, RecoveryStatus.restored);
    expect(remote.created, 2);
    final repository = LocalWorkoutRepository(store: fresh);
    expect(
      (await repository.loadHistory()).map(
        (s) => s.exercises.first.sets.first.repetitions,
      ),
      [7.5, 4],
    );
    final prefill = (await repository.prefill([
      predefinedExercises.firstWhere((e) => e.id == _bench),
    ])).single;
    expect(prefill.sets.map((s) => s.repetitions), [7.5, 0]);
  });

  test('older reader sees unsupported fractional row as incomplete and upgraded reader restores it', () async {
    final integer = _completed(1, repetitions: 4);
    final fraction = _completed(2, repetitions: 4.5);
    final auth = FakeAccounts()..uid = 'A';
    final remote = FakeRemote()
      ..legacyReader = true
      ..data['A'] = {integer.id: integer, fraction.id: fraction};
    final store = _pendingStore();
    final access = WorkoutAccess(store, uid: 'A');
    final legacy = _sync(access, auth, remote);
    await legacy.request(reconcile: true);
    expect(legacy.view.recovery, RecoveryStatus.incomplete);
    expect(legacy.view.records[fraction.id], WorkoutSyncState.rejected);
    expect((await store.readRecords())[fraction.id]!.payload, isNull);
    expect(
      remote.data['A']![fraction.id]!.exercises.first.sets.first.repetitions,
      4.5,
    );
    expect(remote.created, 0);
    legacy.dispose();

    remote.legacyReader = false;
    final upgraded = _sync(access, auth, remote);
    addTearDown(upgraded.dispose);
    await upgraded.request(reconcile: true);
    expect(upgraded.view.recovery, RecoveryStatus.restored);
    expect(upgraded.view.records[fraction.id], WorkoutSyncState.confirmed);
    expect(
      (await LocalWorkoutRepository(
        store: store,
      ).loadHistory()).first.exercises.first.sets.first.repetitions,
      4.5,
    );
    expect(remote.created, 0);
  });

  test(
    'local completion persists exact pending payload without a network call',
    () async {
      final store = _pendingStore();
      final repository = LocalWorkoutRepository(
        store: store,
        clock: () => _time,
      );
      final started = await repository.start(await repository.loadDraft());
      final entered = await repository.save(
        started,
        started.draft!.withExercises([_benchEntry(12)]),
      );
      final draftId = entered.draft!.session.id;
      final finished = await repository.finish(entered);
      final reopened = LocalWorkoutRepository(store: store);
      expect(await reopened.loadDraft(), (
        revision: finished.revision,
        draft: null,
      ));
      expect((await reopened.loadHistory()).single.id, draftId);
      expect(
        (await store.readRecords())[draftId]?.state,
        WorkoutSyncState.pending,
      );
      final local = MemoryWorkoutStore()..seed(_completed(1));
      expect(
        (await local.readRecords()).values.single.state,
        WorkoutSyncState.local,
      );
    },
  );

  test(
    'ambiguous acknowledgment and restart recognize the existing document',
    () async {
      final store = _pendingStore()..seed(_completed(1));
      final auth = FakeAccounts()..uid = 'A';
      final remote = FakeRemote();
      final access = WorkoutAccess(store, uid: 'A');
      store.failAcknowledgment = true;
      final first = _sync(access, auth, remote);
      await first.request();
      expect(remote.created, 1);
      expect(first.view.failure, BackendFailureKind.other);
      expect(
        (await store.readRecords()).values.single.state,
        WorkoutSyncState.pending,
      );
      first.dispose();

      store.failAcknowledgment = false;
      final second = _sync(access, auth, remote);
      addTearDown(second.dispose);
      await second.request();
      expect(remote.created, 1);
      expect(remote.data['A']!.length, 1);
      expect(
        (await store.readRecords()).values.single.state,
        WorkoutSyncState.confirmed,
      );
    },
  );

  test('conflict and invalid nested records preserve valid history and exclude conflict prefill', () async {
    final local = _completed(2, repetitions: 10);
    final older = _completed(
      1,
      completed: _time.subtract(const Duration(minutes: 2)),
    );
    final store = _pendingStore()..seed(local);
    final auth = FakeAccounts()..uid = 'A';
    final remote = FakeRemote()
      ..data['A'] = {
        local.id: _completed(2, repetitions: 8),
        older.id: older,
        _id(3): null,
      };
    final sync = _sync(WorkoutAccess(store, uid: 'A'), auth, remote);
    addTearDown(sync.dispose);
    await sync.request(reconcile: true);
    expect(sync.view.recovery, RecoveryStatus.incomplete);
    expect(sync.view.records[local.id], WorkoutSyncState.conflict);
    expect(sync.view.records[_id(3)], WorkoutSyncState.rejected);
    expect(sync.view.records[older.id], WorkoutSyncState.confirmed);
    expect(
      remote.data['A']?[local.id]?.exercises.first.sets.first.repetitions,
      8,
    );
    final repository = LocalWorkoutRepository(store: store);
    expect((await repository.loadHistory()).map((session) => session.toMap()), [
      local.toMap(),
      older.toMap(),
    ]);
    final prefill = (await repository.prefill([
      predefinedExercises.firstWhere((exercise) => exercise.id == _bench),
    ])).single;
    expect(prefill.notes, isNull);
    expect(prefill.sets.map((set) => set.repetitions), [12, 0]);
    expect(prefill.sets.map((set) => set.id), isNot(contains('set-1')));
    expect(prefill.sets.last.assistanceKg, 2.5);
    expect(remote.created, 0);
  });

  test(
    'reconciliation follows tied-time pages and later recovers older work',
    () async {
      final store = _pendingStore();
      final auth = FakeAccounts()..uid = 'A';
      final remote = FakeRemote()
        ..data['A'] = {for (var i = 1; i <= 105; i++) _id(i): _completed(i)};
      final sync = _sync(WorkoutAccess(store, uid: 'A'), auth, remote);
      addTearDown(sync.dispose);
      final repository = LocalWorkoutRepository(store: store);
      final open = await repository.start(await repository.loadDraft());
      await sync.request(reconcile: true);
      expect(remote.pages, 3);
      expect(sync.view.recovery, RecoveryStatus.restored);
      expect((await repository.loadHistory()).map((session) => session.id), [
        for (var i = 105; i >= 1; i--) _id(i),
      ]);
      remote.data['A']![_id(200)] = _completed(
        200,
        completed: _time.subtract(const Duration(minutes: 1)),
      );
      await sync.request(reconcile: true, deliberate: true);
      expect((await repository.loadHistory()).last.id, _id(200));
      expect((await repository.loadDraft()).revision, open.revision);
      expect(
        (await repository.loadDraft()).draft!.session.id,
        open.draft!.session.id,
      );
      expect(remote.created, 0);
    },
  );

  for (final downloading in [false, true]) {
    test(
      'account changes during ${downloading ? 'download' : 'upload'}',
      () async {
        final storeA = _pendingStore();
        if (!downloading) storeA.seed(_completed(1));
        final auth = FakeAccounts()..uid = 'A';
        final remote = FakeRemote()
          ..hold = Completer<void>()
          ..data['A'] = downloading ? {_id(2): _completed(2)} : {};
        final a = _sync(WorkoutAccess(storeA, uid: 'A'), auth, remote);
        addTearDown(a.dispose);
        final running = a.request(reconcile: downloading);
        await remote.entered.future;
        auth.uid = 'B';
        final storeB = _pendingStore();
        final b = _sync(WorkoutAccess(storeB, uid: 'B'), auth, remote);
        addTearDown(b.dispose);
        remote.hold!.complete();
        await running;
        await b.request(reconcile: true);
        expect(remote.data['B'], isNull);
        expect(await storeB.readRecords(), isEmpty);
        expect(
          (await storeA.readRecords()).values.map((row) => row.state),
          downloading ? isEmpty : [WorkoutSyncState.pending],
        );
        if (!downloading) {
          auth.uid = 'A';
          final resumed = _sync(WorkoutAccess(storeA, uid: 'A'), auth, remote);
          addTearDown(resumed.dispose);
          await resumed.request();
          expect(
            (await storeA.readRecords()).values.single.state,
            WorkoutSyncState.confirmed,
          );
        }
      },
    );
  }

  test('unknown server outcome retries the same stable document ID', () async {
    final store = _pendingStore()..seed(_completed(1));
    final auth = FakeAccounts()..uid = 'A';
    final remote = FakeRemote()..failAfterCommit = true;
    final sync = _sync(WorkoutAccess(store, uid: 'A'), auth, remote);
    addTearDown(sync.dispose);
    await sync.request();
    expect(remote.created, 1);
    expect(sync.view.failure, BackendFailureKind.network);
    expect(
      (await store.readRecords()).values.single.state,
      WorkoutSyncState.pending,
    );
    await sync.request(deliberate: true);
    expect(remote.created, 1);
    expect(
      (await store.readRecords()).values.single.state,
      WorkoutSyncState.confirmed,
    );
  });

  test('permission denial stops the run and retains pending records', () async {
    final store = _pendingStore()..seed(_completed(1));
    final auth = FakeAccounts()..uid = 'A';
    final remote = FakeRemote()..denied = true;
    final denied = <BackendFailureKind>[];
    final sync = WorkoutSync(
      WorkoutAccess(store, uid: 'A'),
      _backend(auth, remote),
      authorizationFailed: (kind) async => denied.add(kind),
    );
    addTearDown(sync.dispose);
    await sync.request(reconcile: true);
    expect(denied, [BackendFailureKind.access]);
    expect(remote.pages, 0);
    expect(
      (await store.readRecords()).values.single.state,
      WorkoutSyncState.pending,
    );
  });
  test('local and remote deletion strip payload and never resurrect across devices', () async {
    final older = _completed(1, completed: _time, repetitions: 6);
    final latest = _completed(
      2,
      completed: _time.add(const Duration(days: 1)),
      repetitions: 9,
    );
    final local = MemoryWorkoutStore()
      ..seed(older)
      ..seed(latest);
    final localRepo = LocalWorkoutRepository(store: local);
    final draft = await localRepo.start(await localRepo.loadDraft());
    await localRepo.deleteCompleted(latest, sync: false, check: () {});
    final afterDraft = await localRepo.loadDraft();
    expect(afterDraft.revision, draft.revision);
    expect(afterDraft.draft!.toMap(), draft.draft!.toMap());
    expect((await local.readRecords())[latest.id]!.payload, isNull);
    expect((await localRepo.loadHistory()).single.id, older.id);
    expect((await localRepo.loadReferenceHistory()).single.id, older.id);
    expect(
      (await localRepo.prefill([
        predefinedExercises.firstWhere((e) => e.id == _bench),
      ])).single.sets.first.repetitions,
      6,
    );

    final auth = FakeAccounts()..uid = 'A';
    final remote = FakeRemote()
      ..data['A'] = {older.id: older, latest.id: latest}
      ..data['B'] = {latest.id: latest};
    final store = _pendingStore()
      ..seed(older)
      ..seed(latest);
    final repo = LocalWorkoutRepository(store: store);
    await repo.deleteCompleted(latest, sync: true, check: () {});
    expect((await repo.loadHistory()).single.id, older.id);
    expect((await repo.loadReferenceHistory()).single.id, older.id);
    expect(await repo.pendingDeletions(), 1);
    expect((await store.readRecords())[latest.id]!.payload, isNotNull);
    final sync = _sync(WorkoutAccess(store, uid: 'A'), auth, remote);
    addTearDown(sync.dispose);
    await sync.request(reconcile: true);
    expect(await repo.pendingDeletions(), 1);
    expect(remote.data['A']![latest.id], isNotNull);
    remote.deletionEnabled = true;
    await sync.request(deliberate: true);
    expect(await repo.pendingDeletions(), 0);
    expect(
      (await store.readRecords())[latest.id]!.state,
      WorkoutSyncState.deleted,
    );
    expect((await store.readRecords())[latest.id]!.payload, isNull);
    expect(remote.data['A']!.containsKey(latest.id), isFalse);
    expect(remote.tombstones['A']!.containsKey(latest.id), isTrue);
    expect(remote.data['B']![latest.id], isNotNull);
    expect(remote.deletions, 1);
    // Capability pause does not stop reads or idempotent confirmations.
    remote.deletionEnabled = false;
    final stale = _pendingStore()..seed(latest);
    final staleBytes = (await stale.readRecords())[latest.id]!.payload;
    final staleSync = _sync(WorkoutAccess(stale, uid: 'A'), auth, remote);
    addTearDown(staleSync.dispose);
    await staleSync.request(reconcile: true);
    expect(
      (await stale.readRecords())[latest.id]!.state,
      WorkoutSyncState.deletedQuarantined,
    );
    expect((await stale.readRecords())[latest.id]!.payload, staleBytes);
    expect(
      (await LocalWorkoutRepository(store: stale).loadHistory()).single.id,
      older.id,
    );
    final confirmed = MemoryWorkoutStore()
      ..completionState = WorkoutSyncState.confirmed
      ..seed(latest);
    final confirmedSync = _sync(
      WorkoutAccess(confirmed, uid: 'A'),
      auth,
      remote,
    );
    addTearDown(confirmedSync.dispose);
    await confirmedSync.request(reconcile: true);
    expect(
      (await confirmed.readRecords())[latest.id]!.state,
      WorkoutSyncState.deleted,
    );
    expect((await confirmed.readRecords())[latest.id]!.payload, isNull);
    final fresh = _pendingStore();
    final freshSync = _sync(WorkoutAccess(fresh, uid: 'A'), auth, remote);
    addTearDown(freshSync.dispose);
    await freshSync.request(reconcile: true);
    expect(
      (await LocalWorkoutRepository(store: fresh).loadHistory()).single.id,
      older.id,
    );
    expect(
      (await fresh.readRecords())[latest.id]!.state,
      WorkoutSyncState.deleted,
    );
    expect(remote.deletions, 1);
  });

  test('failed deletion acknowledgment is retryable, and a conflicting remote is preserved', () async {
    final session = _completed(1);
    final auth = FakeAccounts()..uid = 'A';
    final remote = FakeRemote()
      ..deletionEnabled = true
      ..failAfterCommit = true
      ..data['A'] = {session.id: session};
    final store = _pendingStore()..seed(session);
    final repo = LocalWorkoutRepository(store: store);
    await repo.deleteCompleted(session, sync: true, check: () {});
    final sync = _sync(WorkoutAccess(store, uid: 'A'), auth, remote);
    addTearDown(sync.dispose);
    await sync.request();
    expect(await repo.pendingDeletions(), 1);
    expect(await repo.loadHistory(), isEmpty);
    expect(remote.deletions, 1);
    remote.failAfterCommit = false;
    remote.deletionEnabled = false;
    await sync.request(deliberate: true);
    expect(await repo.pendingDeletions(), 0);
    expect((await store.readRecords())[session.id]!.payload, isNull);
    expect(remote.deletions, 1);

    final other = _completed(2);
    final changed = _completed(2, repetitions: 33);
    remote.data['A']![other.id] = changed;
    store.seed(other);
    await repo.deleteCompleted(other, sync: true, check: () {});
    remote.deletionEnabled = true;
    await sync.request(reconcile: true, deliberate: true);
    expect(remote.data['A']![other.id]!.toMap(), changed.toMap());
    expect(sync.view.deletionConflicts, {other.id});
    expect(
      (await store.readRecords())[other.id]!.state,
      WorkoutSyncState.conflict,
    );
    expect((await repo.loadHistory()).single.toMap(), other.toMap());
  });

  test(
    'deletion racing a pending upload survives compare-and-set and retry',
    () async {
      final session = _completed(1);
      final auth = FakeAccounts()..uid = 'A';
      final remote = FakeRemote()
        ..deletionEnabled = true
        ..hold = Completer<void>();
      final store = _pendingStore()..seed(session);
      final repo = LocalWorkoutRepository(store: store);
      final sync = _sync(WorkoutAccess(store, uid: 'A'), auth, remote);
      addTearDown(sync.dispose);
      final running = sync.request();
      await remote.entered.future;
      await repo.deleteCompleted(session, sync: true, check: () {});
      expect(await repo.loadHistory(), isEmpty);
      final retry = sync.request();
      remote.hold!.complete();
      await running;
      await retry;
      expect(
        (await store.readRecords())[session.id]!.state,
        WorkoutSyncState.deleted,
      );
      expect((await store.readRecords())[session.id]!.payload, isNull);
      expect(await repo.loadHistory(), isEmpty);
      expect(remote.data['A']!.containsKey(session.id), isFalse);
      expect(remote.tombstones['A']!.containsKey(session.id), isTrue);
    },
  );

  test('unsynced deletion writes only marker; canceled account session cannot delete remotely', () async {
    final session = _completed(1);
    final auth = FakeAccounts()..uid = 'A';
    final remote = FakeRemote()
      ..deletionEnabled = true
      ..hold = Completer<void>();
    final store = _pendingStore()..seed(session);
    final repo = LocalWorkoutRepository(store: store);
    await repo.deleteCompleted(session, sync: true, check: () {});
    final sync = _sync(WorkoutAccess(store, uid: 'A'), auth, remote);
    final running = sync.request();
    await remote.entered.future;
    auth.uid = 'B';
    remote.hold!.complete();
    await running;
    expect(remote.deletions, 0);
    expect(await repo.pendingDeletions(), 1);
    sync.dispose();
    auth.uid = 'A';
    final resumed = _sync(WorkoutAccess(store, uid: 'A'), auth, remote);
    addTearDown(resumed.dispose);
    await resumed.request();
    expect(remote.deletions, 1);
    expect(remote.created, 0);
    expect(remote.tombstones['A']!.containsKey(session.id), isTrue);
    expect((await store.readRecords())[session.id]!.payload, isNull);
  });

  test('malformed deletion intent is isolated without blocking valid uploads and recovery', () async {
    final session = _completed(1);
    final recovered = _completed(2);
    final auth = FakeAccounts()..uid = 'A';
    final remote = FakeRemote()
      ..deletionEnabled = true
      ..data['A'] = {recovered.id: recovered};
    final store = _pendingStore()..seed(session);
    const invalid = (
      payload: 'invalid-json',
      state: WorkoutSyncState.deletionPending,
      issue: null,
    );
    await store.applyRecords({'broken': (expected: null, next: invalid)});
    final sync = _sync(WorkoutAccess(store, uid: 'A'), auth, remote);
    addTearDown(sync.dispose);
    await sync.request(reconcile: true);
    expect(remote.created, 1);
    expect(remote.deletions, 0);
    expect(sync.view.deletionConflicts, {'broken'});
    expect((await store.readRecords())['broken']!.payload, invalid.payload);
    expect(
      (await LocalWorkoutRepository(
        store: store,
      ).loadHistory()).map((s) => s.id).toSet(),
      {session.id, recovered.id},
    );
  });

  test(
    'malformed local counterpart does not block a reconciliation page',
    () async {
      final counterpart = _completed(4);
      final deleted = _completed(3);
      final recovered = _completed(2);
      final upload = _completed(1);
      final store = _pendingStore()..seed(upload);
      const invalid = (
        payload: 'malformed-json',
        state: WorkoutSyncState.pending,
        issue: null,
      );
      final invalidConfirmed = (
        payload: jsonEncode({'id': _id(5), 'startedAtMs': 'invalid'}),
        state: WorkoutSyncState.confirmed,
        issue: null,
      );
      final confirmedCounterpart = _completed(5);
      await store.applyRecords({
        counterpart.id: (expected: null, next: invalid),
        confirmedCounterpart.id: (expected: null, next: invalidConfirmed),
      });
      final remote = FakeRemote()
        ..deletionEnabled = true
        ..data['A'] = {
          counterpart.id: counterpart,
          confirmedCounterpart.id: confirmedCounterpart,
          deleted.id: deleted,
          recovered.id: recovered,
        };
      await remote.deleteWorkout('A', deleted, () {});
      final auth = FakeAccounts()..uid = 'A';
      final sync = _sync(WorkoutAccess(store, uid: 'A'), auth, remote);
      addTearDown(sync.dispose);
      await sync.request(reconcile: true);
      final rows = await store.readRecords();
      expect(rows[counterpart.id], (
        payload: invalid.payload,
        state: WorkoutSyncState.conflict,
        issue: 'local-invalid',
      ));
      expect(rows[confirmedCounterpart.id], (
        payload: invalidConfirmed.payload,
        state: WorkoutSyncState.conflict,
        issue: 'local-invalid',
      ));
      expect(rows[deleted.id]!.state, WorkoutSyncState.deleted);
      expect(rows[recovered.id]!.state, WorkoutSyncState.confirmed);
      expect(rows[upload.id]!.state, WorkoutSyncState.confirmed);
      expect(sync.view.recovery, RecoveryStatus.restored);
      final repo = LocalWorkoutRepository(store: store);
      expect((await repo.loadHistory()).map((s) => s.id).toSet(), {
        upload.id,
        recovered.id,
      });
      expect((await repo.loadReferenceHistory()).map((s) => s.id).toSet(), {
        upload.id,
        recovered.id,
      });
      await sync.request(reconcile: true, deliberate: true);
      expect(await store.readRecords(), rows);
    },
  );

  test('remote tombstone quarantines previously conflicting and malformed bytes, never reappearing', () async {
    final local = _completed(1, repetitions: 9);
    final actual = _completed(1, repetitions: 6);
    final broken = _completed(2);
    final unsentBroken = _completed(3);
    final auth = FakeAccounts()..uid = 'A';
    final remote = FakeRemote()
      ..deletionEnabled = true
      ..data['A'] = {actual.id: actual, broken.id: broken};
    final store = _pendingStore()..seed(local);
    final sync = _sync(WorkoutAccess(store, uid: 'A'), auth, remote);
    addTearDown(sync.dispose);
    await sync.request(reconcile: true);
    final conflict = (await store.readRecords())[local.id]!;
    expect(conflict.state, WorkoutSyncState.conflict);
    final malformed = (
      payload: '{"id":"${broken.id}"}',
      state: WorkoutSyncState.deletionPending,
      issue: 'deletion-invalid',
    );
    final previous = (await store.readRecords())[broken.id];
    await store.applyRecords({
      broken.id: (expected: previous, next: malformed),
    });
    const corruptUpload = (
      payload: 'broken-json',
      state: WorkoutSyncState.pending,
      issue: null,
    );
    await store.applyRecords({
      unsentBroken.id: (expected: null, next: corruptUpload),
    });
    remote.data['A']![unsentBroken.id] = unsentBroken;
    await remote.deleteWorkout('A', unsentBroken, () {});
    await remote.deleteWorkout('A', actual, () {});
    await remote.deleteWorkout('A', broken, () {});
    await sync.request(reconcile: true, deliberate: true);
    final repo = LocalWorkoutRepository(store: store);
    final rows = await store.readRecords();
    expect(rows[local.id]!.state, WorkoutSyncState.deletedQuarantined);
    expect(rows[local.id]!.payload, conflict.payload);
    expect(rows[broken.id]!.state, WorkoutSyncState.deletedQuarantined);
    expect(rows[broken.id]!.payload, malformed.payload);
    expect(rows[unsentBroken.id]!.state, WorkoutSyncState.deletedQuarantined);
    expect(rows[unsentBroken.id]!.payload, corruptUpload.payload);
    expect(await repo.loadHistory(), isEmpty);
    expect(await repo.loadReferenceHistory(), isEmpty);
    expect(await repo.pendingDeletions(), 0);
    expect(
      (await repo.prefill([
        predefinedExercises.firstWhere((e) => e.id == _bench),
      ])).single.sets,
      isEmpty,
    );
    await sync.request(reconcile: true, deliberate: true);
    expect(await store.readRecords(), rows);
    expect(remote.deletions, 3);
    expect(remote.created, 0);
  });

  test('structurally incomplete but decodable local intent never reserves remote ID', () async {
    final original = _completed(3);
    final shell = jsonEncode({...original.toMap()}..remove('exercises'));
    // Permissive local decoder accepts the shell; strict deletion validation must not.
    expect(decodeLocalWorkout(shell).exercises, isEmpty);
    final malformed = (
      payload: shell,
      state: WorkoutSyncState.deletionPending,
      issue: null,
    );
    final missingIndex = _completed(4);
    final missingIndexPayload = jsonEncode(
      {...missingIndex.toMap()}..remove('exerciseIds'),
    );
    expect(decodeLocalWorkout(missingIndexPayload).exercises, isNotEmpty);
    final other = (
      payload: missingIndexPayload,
      state: WorkoutSyncState.deletionPending,
      issue: null,
    );
    final store = _pendingStore();
    await store.applyRecords({
      original.id: (expected: null, next: malformed),
      missingIndex.id: (expected: null, next: other),
    });
    final remote = FakeRemote()..deletionEnabled = true;
    final auth = FakeAccounts()..uid = 'A';
    final sync = _sync(WorkoutAccess(store, uid: 'A'), auth, remote);
    addTearDown(sync.dispose);
    await sync.request(reconcile: true);
    expect(remote.deletions, 0);
    expect(remote.tombstones['A'], isNull);
    expect(sync.view.deletionConflicts, {original.id, missingIndex.id});
    expect((await store.readRecords())[original.id]!.payload, shell);
    expect(
      (await store.readRecords())[missingIndex.id]!.payload,
      missingIndexPayload,
    );
    expect(await LocalWorkoutRepository(store: store).loadHistory(), isEmpty);
  });

  test('valid legacy local workout exceeding upload limits can still request deletion', () async {
    final session = WorkoutSession(
      id: _id(7),
      startedAt: _time,
      completedAt: _time,
      notes: 'x' * 4097,
      exercises: [
        WorkoutExercise(
          exerciseId: _bench,
          exerciseName: 'Synthetic bench',
          sets: [
            for (var i = 0; i < 251; i++) WorkoutSet(id: 's$i', repetitions: 1),
          ],
        ),
      ],
    );
    expect(() => encodeWorkout(session, 'A'), throwsFormatException);
    expect(
      decodeDeletionIntent(
        jsonEncode(session.toMap()),
        uid: 'A',
        id: session.id,
      ).toMap(),
      session.toMap(),
    );
    expect(
      validDeletedWorkout(
        encodeDeletedWorkout(session, 'A'),
        uid: 'A',
        id: session.id,
      ),
      isTrue,
    );
    final store = _pendingStore()..seed(session);
    final repo = LocalWorkoutRepository(store: store);
    await repo.deleteCompleted(session, sync: true, check: () {});
    final auth = FakeAccounts()..uid = 'A';
    final remote = FakeRemote()..deletionEnabled = true;
    final sync = _sync(WorkoutAccess(store, uid: 'A'), auth, remote);
    addTearDown(sync.dispose);
    await sync.request();
    expect(remote.deletions, 1);
    expect((await store.readRecords())[session.id]!.payload, isNull);
  });

  test('minimal tombstone wire rejects extra fields, mismatched IDs and invalid date', () {
    final session = _completed(1);
    final marker = encodeDeletedWorkout(session, 'A');
    expect(validDeletedWorkout(marker, uid: 'A', id: session.id), isTrue);
    expect(marker.keys.toSet(), {
      'schemaVersion',
      'ownerUid',
      'id',
      'completedAtMs',
    });
    expect(
      validDeletedWorkout(
        {...marker, 'exercises': []},
        uid: 'A',
        id: session.id,
      ),
      isFalse,
    );
    expect(validDeletedWorkout(marker, uid: 'B', id: session.id), isFalse);
    expect(
      validDeletedWorkout(
        {...marker, 'completedAtMs': -1},
        uid: 'A',
        id: session.id,
      ),
      isFalse,
    );
    expect(
      () => decodeWorkout(marker, uid: 'A', id: session.id),
      throwsFormatException,
    );
  });
}

MemoryWorkoutStore _pendingStore() =>
    MemoryWorkoutStore()..completionState = WorkoutSyncState.pending;

SyncBackend _backend(FakeAccounts auth, FakeRemote remote) => (
  environment: 'emulator',
  project: 'demo-gymlog',
  accounts: auth,
  workouts: remote,
);

WorkoutSync _sync(WorkoutAccess access, FakeAccounts auth, FakeRemote remote) =>
    WorkoutSync(
      access,
      _backend(auth, remote),
      authorizationFailed: (_) async {},
    );

class FakeAccounts implements AccountSource {
  String? uid;

  @override
  String? get currentUid => uid;

  @override
  Stream<AccountIdentity?> watchIdentity() => const Stream.empty();

  @override
  Stream<String?> watchUserId() => const Stream.empty();

  @override
  Future<bool> fetchAdmission(String uid) async => true;

  @override
  Future<AccountIdentity> refreshIdentity(String uid) async =>
      (uid: uid, email: '$uid@example.test', verified: true);

  @override
  Future<void> signOut() async {
    uid = null;
  }

  @override
  Future<void> signIn(String email, String password) async {}

  @override
  Future<void> resetPassword(String email) async {}

  @override
  Future<void> sendVerification() async {}
}

class FakeRemote implements RemoteWorkouts {
  final data = <String, Map<String, WorkoutSession?>>{};
  final tombstones = <String, Map<String, DateTime>>{};
  bool deletionEnabled = false;
  int deletions = 0;
  final entered = Completer<void>();
  Completer<void>? hold;
  var created = 0;
  var pages = 0;
  bool denied = false;
  bool failAfterCommit = false;
  bool fractionalEnabled = false;
  bool advancedEnabled = false;
  bool advancedReader = true;
  bool legacyReader = false;

  Future<void> _wait(void Function() check) async {
    check();
    if (!entered.isCompleted) entered.complete();
    await hold?.future;
    check();
    if (denied) throw const BackendFailure(BackendFailureKind.access);
  }

  @override
  Future<WorkoutPage> page(
    String uid,
    Object? cursor,
    void Function() check,
  ) async {
    await _wait(check);
    pages++;
    final markers = tombstones[uid] ?? {};
    final rows =
        <String, WorkoutSession?>{
          ...?data[uid],
          for (final id in markers.keys) id: null,
        }.entries.toList()..sort((a, b) {
          final byTime = (b.value?.completedAt ?? markers[b.key] ?? _time)
              .compareTo(a.value?.completedAt ?? markers[a.key] ?? _time);
          return byTime == 0 ? b.key.compareTo(a.key) : byTime;
        });
    final position = cursor == null
        ? 0
        : rows.indexWhere((row) => row.key == cursor) + 1;
    final batch = rows.skip(position).take(50).toList();
    return (
      workouts: [
        for (final row in batch)
          (
            id: row.key,
            deleted: markers.containsKey(row.key),
            session:
                row.value != null &&
                    ((legacyReader &&
                            encodeWorkout(row.value!, uid)['schemaVersion'] !=
                                integerWorkoutSchema) ||
                        (!advancedReader &&
                            encodeWorkout(row.value!, uid)['schemaVersion'] ==
                                advancedWorkoutSchema))
                ? null
                : row.value,
          ),
      ],
      next: batch.length == 50 ? batch.last.key : null,
    );
  }

  @override
  Future<DeletionResult> deleteWorkout(
    String uid,
    WorkoutSession session,
    void Function() check,
  ) async {
    await _wait(check);
    final markers = tombstones.putIfAbsent(uid, () => {});
    if (markers.containsKey(session.id)) return DeletionResult.confirmed;
    final rows = data.putIfAbsent(uid, () => {});
    if (rows.containsKey(session.id) &&
        (rows[session.id] == null ||
            !equivalentWorkouts(session, rows[session.id]!))) {
      return DeletionResult.conflict;
    }
    if (!deletionEnabled) return DeletionResult.deferred;
    rows.remove(session.id);
    markers[session.id] = session.completedAt!;
    deletions++;
    if (failAfterCommit) throw const BackendFailure(BackendFailureKind.network);
    return DeletionResult.confirmed;
  }

  @override
  Future<UploadResult> upload(
    String uid,
    WorkoutSession session,
    Map<String, Object?> content,
    void Function() check,
  ) async {
    await _wait(check);
    if (tombstones[uid]?.containsKey(session.id) ?? false) {
      return UploadResult.deleted;
    }
    final rows = data.putIfAbsent(uid, () => {});
    if (rows.containsKey(session.id)) {
      final existing = rows[session.id];
      if (existing == null) return UploadResult.invalidRemote;
      return equivalentWorkouts(existing, session)
          ? UploadResult.confirmed
          : UploadResult.conflict;
    }
    if ((content['schemaVersion'] == fractionalWorkoutSchema &&
            !fractionalEnabled) ||
        (content['schemaVersion'] == advancedWorkoutSchema &&
            (!advancedEnabled || !fractionalEnabled))) {
      return UploadResult.deferredSchema;
    }
    rows[session.id] = decodeWorkout(
      jsonDecode(jsonEncode(content)) as Map<String, Object?>,
      uid: uid,
      id: session.id,
    );
    created++;
    if (failAfterCommit) {
      throw const BackendFailure(BackendFailureKind.network);
    }
    return UploadResult.confirmed;
  }
}
