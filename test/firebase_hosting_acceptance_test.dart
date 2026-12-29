@TestOn('browser')
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:firebase_core_web/firebase_core_web.dart';
import 'package:firebase_auth_web/firebase_auth_web.dart';
import 'package:cloud_firestore_web/cloud_firestore_web.dart';
import 'package:gymlog/features/health/health_record.dart';
import 'package:gymlog/features/health/health_store.dart';
import 'package:gymlog/features/health/health_sync.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/sync/firebase_backend.dart';
import 'package:gymlog/features/sync/sync_backend.dart';
import 'package:gymlog/features/sync/workout_sync.dart';
import 'package:gymlog/features/trainer/coaching_subject.dart';
import 'package:gymlog/features/trainer/trainer_roster.dart';
import 'package:gymlog/features/workout/custom_catalog_store.dart';
import 'package:gymlog/features/workout/custom_exercise.dart';
import 'package:gymlog/features/workout/exercise.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/storage/workout_store_web.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_session.dart';

// Explicit opt-in; cannot use production Firebase options. The command starts
// fresh local demo Auth and Firestore emulators and only seeds synthetic users.
const enabled = bool.fromEnvironment('GYMLOG_HOSTING_ACCEPTANCE');

Future<void> addPending(SyncWorkoutStore store, WorkoutSession session) async {
  expect(
    await store.applyRecords({
      session.id: (
        expected: null,
        next: (
          payload: jsonEncode(session.toMap()),
          state: WorkoutSyncState.pending,
          issue: null,
        ),
      ),
    }),
    isTrue,
  );
}

WorkoutSession workout(Exercise exercise, num reps) {
  final time = DateTime.utc(2025, 1, 13);
  return WorkoutSession(
    id: newWorkoutId(),
    startedAt: time,
    completedAt: time,
    exercises: [
      WorkoutExercise(
        exerciseId: exercise.id,
        exerciseName: exercise.name,
        sets: [
          WorkoutSet(
            id: newWorkoutId(),
            weightKg: 20.25,
            repetitions: reps,
            restSeconds: 30,
          ),
        ],
      ),
    ],
  );
}

Future<void> reconcile(
  SyncBackend backend,
  String uid,
  SyncWorkoutStore store,
) async {
  final sync = WorkoutSync(
    WorkoutAccess(store, uid: uid),
    backend,
    authorizationFailed: (_) async {},
  );
  try {
    await sync.request(reconcile: true, deliberate: true);
    expect(sync.view.recovery, RecoveryStatus.restored);
    expect(sync.view.failure, isNull);
  } finally {
    sync.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'real Web SDK and fresh IndexedDB stores round trip demo data, scoped custom catalog, health and coaching',
    () async {
      // flutter test --platform chrome does not execute the generated app
      // web-plugin registrant. Explicitly register actual locked adapters.
      FirebaseCoreWeb.registerWith(webPluginRegistrar);
      FirebaseAuthWeb.registerWith(webPluginRegistrar);
      FirebaseFirestoreWeb.registerWith(webPluginRegistrar);
      final initialized = await bootstrapBackend(
        mode: 'emulator',
        rethrowEmulatorErrors: true,
      );
      expect(initialized.backend, isNotNull);
      final backend = initialized.backend!;
      expect(backend.project, 'demo-gymlog');
      expect(backend.environment, 'emulator');
      final account = backend.accounts;
      final nonce = newWorkoutId();
      SyncWorkoutStore store(String name) =>
          createWorkoutStore('phase7-demo:$nonce:$name');
      void check() {}
      try {
        await account.signIn('pilot-a@example.test', 'Synthetic-demo-123');
        final uid = account.currentUid!;
        expect((await account.refreshIdentity(uid)).verified, isTrue);
        expect(await account.fetchAdmission(uid), isTrue);
        final custom = newCustomExercise(
          'Synthetic phase seven press',
          MeasurementProfile.strength,
          MuscleGroup.chest,
        );
        final catalog = account as CustomCatalogSource;
        expect(
          (await catalog.createCustomExercise(uid, custom, check)).id,
          custom.id,
        );
        final first = store('personal-first');
        final second = store('personal-second');
        final session = workout(custom, 7.5);
        await addPending(first, session);
        await reconcile(backend, uid, first);
        await reconcile(backend, uid, second);
        expect(
          (await LocalWorkoutRepository(
            store: second,
          ).loadHistory()).single.exercises.single.sets.single.repetitions,
          7.5,
        );
        final reverse = workout(custom, 6.25);
        await addPending(second, reverse);
        await reconcile(backend, uid, second);
        await reconcile(backend, uid, first);
        expect(
          (await first.readRecords()).keys,
          unorderedEquals([session.id, reverse.id]),
        );
        expect(
          (await LocalWorkoutRepository(store: first).loadHistory())
              .where((s) => s.id == reverse.id)
              .single
              .exercises
              .single
              .sets
              .single
              .repetitions,
          6.25,
        );
        expect(
          (await catalog.readCustomCatalog(
            uid,
            check,
          ))!.singleWhere((e) => e.id == custom.id).name,
          custom.name,
        );
        final roster = account as TrainerRosterSource;
        await roster.enableTrainer(uid, check);
        final clientA = ClientProfile(
          id: newWorkoutId(),
          name: 'Synthetic client A',
        );
        final clientB = ClientProfile(
          id: newWorkoutId(),
          name: 'Synthetic client B',
        );
        expect(await roster.saveClient(uid, null, clientA, check), isTrue);
        expect(await roster.saveClient(uid, null, clientB, check), isTrue);
        final source = account as CoachingWorkspaceSource;
        final a = await source.openCoachingSubject(uid, clientA.id, check);
        final b = await source.openCoachingSubject(uid, clientB.id, check);
        final coachingBackend = (
          environment: backend.environment,
          project: backend.project,
          accounts: account,
          workouts: a.remote,
        );
        final a1 = store('client-a-1');
        final a2 = store('client-a-2');
        final aWorkout = workout(custom, 4.5);
        await addPending(a1, aWorkout);
        await reconcile(coachingBackend, uid, a1);
        await reconcile(coachingBackend, uid, a2);
        expect(
          (await LocalWorkoutRepository(
            store: a2,
          ).loadHistory()).single.exercises.single.sets.single.repetitions,
          4.5,
        );
        expect((await b.remote.page(uid, null, check)).workouts, isEmpty);
        expect(
          (await first.readRecords()).keys,
          unorderedEquals([session.id, reverse.id]),
        );
        final healthRemote = a.remote as RemoteHealthRecords;
        final h1 = HealthStore(
          store('health-a-1'),
          signedIn: true,
          check: check,
        );
        final h2 = HealthStore(
          store('health-a-2'),
          signedIn: true,
          check: check,
        );
        final record = HealthRecord.body(
          id: newWorkoutId(),
          date: '2025-01-13',
          weightKg: 81.25,
          bodyFatPercent: 19.5,
        );
        await h1.save(record);
        HealthSync health(HealthStore local) => HealthSync(
          local,
          uid,
          healthRemote,
          check: check,
          onAuthorizationFailure: (_) async {},
        );
        expect(await health(h1).synchronize(), HealthSyncStatus.synced);
        expect(await health(h2).synchronize(), HealthSyncStatus.synced);
        expect((await h2.read()).records.single.equivalent(record), isTrue);
        expect(
          (await (b.remote as RemoteHealthRecords).healthPage(
            uid,
            null,
            check,
          )).records,
          isEmpty,
        );
        await account.signOut();
        await account.signIn('pilot-b@example.test', 'Synthetic-demo-123');
        final uidB = account.currentUid!;
        expect(uidB, isNot(uid));
        expect(
          (await backend.workouts.page(uidB, null, check)).workouts,
          isEmpty,
        );
        expect((await catalog.readCustomCatalog(uidB, check)), isEmpty);
        await expectLater(a.remote.page(uid, null, check), throwsA(anything));
        await account.signOut();
        await account.signIn('unapproved@example.test', 'Synthetic-demo-123');
        expect(await account.fetchAdmission(account.currentUid!), isFalse);
        await expectLater(
          backend.workouts.page(account.currentUid!, null, check),
          throwsA(anything),
        );
        await account.signOut();
        await account.signIn('unverified@example.test', 'Synthetic-demo-123');
        final unverifiedUid = account.currentUid!;
        expect(
          (await account.refreshIdentity(unverifiedUid)).verified,
          isFalse,
        );
        await expectLater(
          backend.workouts.page(unverifiedUid, null, check),
          throwsA(anything),
        );
      } finally {
        await account.signOut();
      }
    },
    skip: !enabled,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
