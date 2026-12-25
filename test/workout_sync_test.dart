import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/core/backend.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/sync/sync_backend.dart';
import 'package:gymlog/features/sync/workout_sync.dart';
import 'package:gymlog/features/sync/workout_wire.dart';
import 'package:gymlog/features/workout/exercise_catalog.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/workout_draft.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_session.dart';

import 'support/memory_workout_store.dart';

const _bench = 'bench-press';
final _time = DateTime.utc(2025, 1, 1);

String _id(int value) => value.toRadixString(16).padLeft(32, '0');

WorkoutSession _completed(
  int value, {
  DateTime? completed,
  int repetitions = 12,
}) => WorkoutSession(
  id: _id(value),
  startedAt: _time.subtract(const Duration(hours: 1)),
  completedAt: completed ?? _time,
  notes: 'Synthetic session',
  exercises: [_benchEntry(repetitions)],
);

WorkoutExercise _benchEntry(int repetitions) => WorkoutExercise(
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
        {...wire, 'schemaVersion': 1.0},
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

  test(
    'conflict and invalid nested records preserve valid history and exclude conflict prefill',
    () async {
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
      expect(
        (await repository.loadHistory()).map((session) => session.toMap()),
        [local.toMap(), older.toMap()],
      );
      final prefill = (await repository.prefill([
        predefinedExercises.firstWhere((exercise) => exercise.id == _bench),
      ])).single;
      expect(prefill.notes, isNull);
      expect(prefill.sets.map((set) => set.repetitions), [12, 0]);
      expect(prefill.sets.map((set) => set.id), isNot(contains('set-1')));
      expect(prefill.sets.last.assistanceKg, 2.5);
      expect(remote.created, 0);
    },
  );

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
  final entered = Completer<void>();
  Completer<void>? hold;
  var created = 0;
  var pages = 0;
  bool denied = false;
  bool failAfterCommit = false;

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
    final rows = (data[uid] ?? {}).entries.toList()
      ..sort((a, b) {
        final byTime = (b.value?.completedAt ?? _time).compareTo(
          a.value?.completedAt ?? _time,
        );
        return byTime == 0 ? b.key.compareTo(a.key) : byTime;
      });
    final position = cursor == null
        ? 0
        : rows.indexWhere((row) => row.key == cursor) + 1;
    final batch = rows.skip(position).take(50).toList();
    return (
      workouts: [for (final row in batch) (id: row.key, session: row.value)],
      next: batch.length == 50 ? batch.last.key : null,
    );
  }

  @override
  Future<UploadResult> upload(
    String uid,
    WorkoutSession session,
    Map<String, Object?> content,
    void Function() check,
  ) async {
    await _wait(check);
    final rows = data.putIfAbsent(uid, () => {});
    if (rows.containsKey(session.id)) {
      final existing = rows[session.id];
      if (existing == null) return UploadResult.invalidRemote;
      return equivalentWorkouts(existing, session)
          ? UploadResult.confirmed
          : UploadResult.conflict;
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
