import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/core/backend.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/sync/workout_sync.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/workout_controller.dart';
import 'package:gymlog/features/workout/workout_session.dart';
import 'package:gymlog/features/workout/workout_previous_result.dart';

import 'support/memory_workout_store.dart';
import 'workout_sync_test.dart' show FakeAccounts, FakeRemote;

void main() {
  test('unknown auth cannot open local or cached account data', () async {
    final auth = _Auth();
    final stores = <String, MemoryWorkoutStore>{};
    final container = _container(auth, stores);
    addTearDown(container.dispose);
    final controller = container.read(accountProvider.notifier);
    expect(container.read(accountProvider).status, AccountStatus.initializing);
    expect(container.read(workoutAccessProvider), isNull);
    controller.useLocalOnly();
    expect(stores, isEmpty);
    auth.emit(null);
    await _settle();
    expect(container.read(accountProvider).status, AccountStatus.signedOut);
    expect(container.read(workoutAccessProvider), isNull);
    controller.useLocalOnly();
    expect(container.read(workoutAccessProvider)!.store, stores['local-only']);
  });

  test(
    'switching identities closes old access and ignores late admission',
    () async {
      final auth = _Auth()..holdAdmission = Completer<void>();
      final stores = <String, MemoryWorkoutStore>{};
      final container = _container(auth, stores);
      addTearDown(container.dispose);
      container.read(accountProvider);
      auth.emit('A');
      await _settle();
      expect(container.read(workoutAccessProvider), isNull);
      final oldRequest = auth.holdAdmission!;
      auth.holdAdmission = null;
      auth.emit('B');
      await _settle();
      final b = container.read(workoutAccessProvider)!;
      expect(b.uid, 'B');
      oldRequest.complete();
      await _settle();
      expect(container.read(workoutAccessProvider), same(b));

      auth.emit('A');
      await _settle();
      final a = container.read(workoutAccessProvider)!;
      expect(b.closed, isTrue);
      expect(a.uid, 'A');
      expect(a.store, isNot(same(b.store)));
      expect(
        accountStorageKey('firebase', 'demo-gymlog', 'A'),
        isNot(accountStorageKey('emulator', 'demo-gymlog', 'A')),
      );
      expect(
        accountStorageKey('firebase', 'different-project', 'A'),
        isNot(accountStorageKey('firebase', 'demo-gymlog', 'A')),
      );
    },
  );

  test(
    'previous workout references never cross an account transition',
    () async {
      final auth = _Auth();
      final stores = <String, MemoryWorkoutStore>{};
      final container = _container(auth, stores);
      addTearDown(container.dispose);
      container.read(accountProvider);
      auth.emit('A');
      await _settle();
      final a = container.read(workoutAccessProvider)!;
      (a.store as MemoryWorkoutStore).seed(
        WorkoutSession(
          id: 'private-a',
          startedAt: DateTime.utc(2025, 1, 1),
          completedAt: DateTime.utc(2025, 1, 1, 1),
          exercises: [
            WorkoutExercise(
              exerciseId: 'bench-press',
              exerciseName: 'Bench press',
              sets: const [WorkoutSet(id: 'a', repetitions: 7)],
            ),
          ],
        ),
      );
      final aProvider = workoutReferenceHistoryProvider(a);
      final listener = container.listen(aProvider.future, (_, _) {});
      addTearDown(listener.close);
      expect((await container.read(aProvider.future)).single.id, 'private-a');
      auth.emit('B');
      await _settle();
      final b = container.read(workoutAccessProvider)!;
      expect(a.closed, isTrue);
      final bProvider = workoutReferenceHistoryProvider(b);
      final bListener = container.listen(bProvider.future, (_, _) {});
      addTearDown(bListener.close);
      expect(await container.read(bProvider.future), isEmpty);
      expect(await container.read(aProvider.future), isEmpty);
    },
  );

  test(
    'live upload conflict replaces the already displayed reference',
    () async {
      final auth = _Auth();
      final remote = FakeRemote()..hold = Completer<void>();
      final stores = <String, MemoryWorkoutStore>{};
      final container = _container(auth, stores, remote: remote);
      addTearDown(container.dispose);
      container.read(accountProvider);
      auth.emit('A');
      await _settle();
      final access = container.read(workoutAccessProvider)!;
      final store = access.store as MemoryWorkoutStore;
      WorkoutSession record(int number, int day, int repetitions) =>
          WorkoutSession(
            id: number.toRadixString(16).padLeft(32, '0'),
            startedAt: DateTime.utc(2025, 1, day),
            completedAt: DateTime.utc(2025, 1, day, 1),
            exercises: [
              WorkoutExercise(
                exerciseId: 'bench-press',
                exerciseName: 'Bench press',
                sets: [
                  WorkoutSet(
                    id: 'set-1',
                    repetitions: repetitions,
                    weightKg: 50,
                  ),
                ],
              ),
            ],
          );
      final older = record(1, 1, 6);
      final pending = record(2, 2, 9);
      store.completionState = WorkoutSyncState.confirmed;
      store.seed(older);
      store.completionState = WorkoutSyncState.pending;
      store.seed(pending);
      remote.data['A'] = {pending.id: record(2, 2, 20)};
      final provider = workoutReferenceHistoryProvider(access);
      final listener = container.listen(provider.future, (_, _) {});
      addTearDown(listener.close);
      await remote.entered.future;
      final before = previousExerciseResult(
        'bench-press',
        await container.read(provider.future),
      );
      expect(before!.sets.single.repetitions, 9);
      final sync = container.read(workoutSyncProvider)!;
      final version = sync.view.historyVersion;
      remote.hold!.complete();
      await sync.request();
      await _settle();
      expect(sync.view.historyVersion, version);
      expect(sync.view.records[pending.id], WorkoutSyncState.conflict);
      final after = previousExerciseResult(
        'bench-press',
        await container.read(provider.future),
      );
      expect(after!.sets.single.repetitions, 6);
      expect(after.completedAt, older.completedAt);
    },
  );

  test(
    'stale deletion confirmation cannot target a newly selected account',
    () async {
      final auth = _Auth();
      final stores = <String, MemoryWorkoutStore>{};
      final container = _container(auth, stores);
      addTearDown(container.dispose);
      container.read(accountProvider);
      auth.emit('A');
      await _settle();
      final a = container.read(workoutAccessProvider)!;
      final record = WorkoutSession(
        id: 'a',
        startedAt: DateTime.utc(2025),
        completedAt: DateTime.utc(2025),
        exercises: [
          WorkoutExercise(
            exerciseId: 'bench-press',
            exerciseName: 'Bench press',
            sets: const [WorkoutSet(id: 'set-1', repetitions: 7)],
          ),
        ],
      );
      (a.store as MemoryWorkoutStore).seed(record);
      final delete = container.read(deleteCompletedWorkoutProvider);
      auth.emit('B');
      await _settle();
      final b = container.read(workoutAccessProvider)!;
      (b.store as MemoryWorkoutStore).seed(record);
      await expectLater(delete(record, a), throwsA(isA<SyncCancelled>()));
      expect(
        (await a.store.readRecords())[record.id]!.state,
        WorkoutSyncState.pending,
      );
      expect(
        (await b.store.readRecords())[record.id]!.state,
        WorkoutSyncState.pending,
      );
    },
  );

  test(
    'offline approval can be resumed only after a previously admitted login',
    () async {
      final auth = _Auth();
      final stores = <String, MemoryWorkoutStore>{};
      final container = _container(auth, stores);
      addTearDown(container.dispose);
      final controller = container.read(accountProvider.notifier);
      auth.emit('A');
      await _settle();
      final access = container.read(workoutAccessProvider)!;
      auth.emit(null);
      await _settle();
      auth.offline = true;
      auth.emit('A');
      await _settle();
      expect(container.read(accountProvider).status, AccountStatus.offline);
      final resumed = container.read(workoutAccessProvider)!;
      expect(resumed.store, access.store);
      expect(access.closed, isTrue);

      auth.offline = false;
      auth.admission = false;
      await controller.onSyncAuthorizationFailure(
        resumed,
        BackendFailureKind.access,
      );
      expect(container.read(accountProvider).status, AccountStatus.notAdmitted);
      expect(container.read(workoutAccessProvider), isNull);
      expect(await resumed.store.readAdmission(), isFalse);

      auth.emit(null);
      await _settle();
      auth.offline = true;
      auth.emit('A');
      await _settle();
      expect(container.read(workoutAccessProvider), isNull);
      auth.emit('B');
      await _settle();
      expect(container.read(accountProvider).status, AccountStatus.offline);
      expect(container.read(workoutAccessProvider), isNull);
    },
  );

  test(
    'sign-out can wait for an outstanding local write and keep it isolated',
    () async {
      final auth = _Auth();
      final stores = <String, MemoryWorkoutStore>{};
      final container = _container(auth, stores);
      addTearDown(container.dispose);
      container.read(accountProvider);
      auth.emit('A');
      await _settle();
      final access = container.read(workoutAccessProvider)!;
      final draft = container.read(scopedWorkoutProvider(access).notifier);
      await _settle();
      final storeA = access.store as MemoryWorkoutStore;
      final writing = Completer<void>();
      storeA.holdWrites = writing;
      final starting = draft.start();
      var flushed = false;
      final finishing = container.read(accountTransitionProvider.notifier).run(
        access,
        draft,
        (saved) async {
          expect(saved, isTrue);
          flushed = true;
        },
      );
      await _settle();
      expect(flushed, isFalse);
      writing.complete();
      await starting;
      await finishing;
      final savedA = await storeA.readDraft();
      expect(savedA.id, isNotNull);
      auth.emit(null);
      await _settle();
      auth.emit('B');
      await _settle();
      final storeB = container.read(workoutAccessProvider)!.store;
      expect((await storeB.readDraft()).id, isNull);
      expect((await storeA.readDraft()).id, savedA.id);
    },
  );
}

ProviderContainer _container(
  _Auth auth,
  Map<String, MemoryWorkoutStore> stores, {
  FakeRemote? remote,
}) {
  addTearDown(auth.events.close);
  return ProviderContainer(
    overrides: [
      backendBootstrapProvider.overrideWithValue((
        configured: true,
        backend: (
          environment: 'emulator',
          project: 'demo-gymlog',
          accounts: auth,
          workouts: remote ?? FakeRemote(),
        ),
      )),
      scopedStoreFactoryProvider.overrideWithValue(
        (scope) => stores.putIfAbsent(
          scope,
          () =>
              MemoryWorkoutStore()..completionState = WorkoutSyncState.pending,
        ),
      ),
    ],
  );
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

class _Auth extends FakeAccounts {
  final events = StreamController<AccountIdentity?>.broadcast();
  Completer<void>? holdAdmission;
  bool offline = false;
  bool admission = true;

  void emit(String? user) {
    uid = user;
    events.add(
      user == null
          ? null
          : (uid: user, email: '$user@example.test', verified: true),
    );
  }

  @override
  Stream<AccountIdentity?> watchIdentity() => events.stream;

  @override
  Future<AccountIdentity> refreshIdentity(String uid) {
    if (offline) throw const BackendFailure(BackendFailureKind.network);
    return super.refreshIdentity(uid);
  }

  @override
  Future<bool> fetchAdmission(String uid) async {
    await holdAdmission?.future;
    return admission;
  }
}
