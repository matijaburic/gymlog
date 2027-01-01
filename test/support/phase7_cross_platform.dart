import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/health/health_record.dart';
import 'package:gymlog/features/programs/plan_sync.dart';
import 'package:gymlog/features/programs/program_store.dart';
import 'package:gymlog/features/programs/template_store.dart';
import 'package:gymlog/features/programs/training_program.dart';
import 'package:gymlog/features/programs/workout_template.dart';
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
import 'package:gymlog/features/workout/storage/workout_store_native.dart'
    if (dart.library.js_interop) 'package:gymlog/features/workout/storage/workout_store_web.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_session.dart';

const crossPhase = String.fromEnvironment('GYMLOG_CROSS_PHASE');
const _clientA = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _clientB = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const _personalAndroid = '11111111111111111111111111111111';
const _personalWeb = '22222222222222222222222222222222';
const _clientAndroid = '33333333333333333333333333333333';
const _templateId = '44444444444444444444444444444444';
const _programId = '99999999999999999999999999999999';
const _dayId = 'dddddddddddddddddddddddddddddddd';
const _bodyAndroid = '55555555555555555555555555555555';
const _bodyWeb = '66666666666666666666666666666666';
const _clientBodyAndroid = '77777777777777777777777777777777';
const _clientBodyWeb = '88888888888888888888888888888888';

Future<void> crossPlatformAcceptance() async {
  if (!(kIsWeb && crossPhase == 'web') &&
      !(!kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android &&
          kDebugMode &&
          (crossPhase == 'android-seed' || crossPhase == 'android-verify'))) {
    throw StateError('Unexpected synthetic acceptance target');
  }
  final boot = await bootstrapBackend(
    mode: 'emulator',
    rethrowEmulatorErrors: true,
  );
  final backend = boot.backend!;
  expect(backend.project, 'demo-gymlog');
  expect(backend.environment, 'emulator');
  final account = backend.accounts;
  final nonce = newWorkoutId();
  SyncWorkoutStore store(String name) =>
      createWorkoutStore('phase7-cross:$crossPhase:$nonce:$name');
  void check() {}
  final firestore = FirebaseFirestore.instanceFor(
    app: Firebase.app('demo-gymlog'),
  );
  final expectedExercise = newCustomExercise(
    'Synthetic cross-platform press',
    MeasurementProfile.strength,
    MuscleGroup.chest,
  );
  Future<void> sync(
    SyncBackend target,
    String uid,
    SyncWorkoutStore local,
  ) async {
    final service = WorkoutSync(
      WorkoutAccess(local, uid: uid),
      target,
      authorizationFailed: (_) async {},
    );
    try {
      await service.request(reconcile: true, deliberate: true);
      expect(service.view.recovery, RecoveryStatus.restored);
      expect(service.view.failure, isNull);
    } finally {
      service.dispose();
    }
  }

  WorkoutSession session(String id, num repetitions) {
    final date = DateTime.utc(2025, 1, 13);
    return WorkoutSession(
      id: id,
      startedAt: date,
      completedAt: date,
      exercises: [
        WorkoutExercise(
          exerciseId: expectedExercise.id,
          exerciseName: expectedExercise.name,
          sets: [
            WorkoutSet(
              id: newWorkoutId(),
              weightKg: 20.25,
              repetitions: repetitions,
              restSeconds: 30,
            ),
          ],
        ),
      ],
    );
  }

  Future<void> writeOffline(
    SyncWorkoutStore local,
    WorkoutSession workout,
  ) async {
    await firestore.disableNetwork();
    try {
      expect(
        await local.applyRecords({
          workout.id: (
            expected: null,
            next: (
              payload: jsonEncode(workout.toMap()),
              state: WorkoutSyncState.pending,
              issue: null,
            ),
          ),
        }),
        isTrue,
      );
      expect(
        (await local.readRecords())[workout.id]?.state,
        WorkoutSyncState.pending,
      );
    } finally {
      await firestore.enableNetwork();
    }
  }

  Future<void> verifyHistory(
    SyncWorkoutStore local,
    Map<String, num> expected,
  ) async {
    final history = await LocalWorkoutRepository(store: local).loadHistory();
    expect(history.map((s) => s.id), unorderedEquals(expected.keys));
    for (final item in history) {
      final exercise = item.exercises.single;
      expect(exercise.exerciseId, expectedExercise.id);
      expect(exercise.sets.single.repetitions, expected[item.id]);
      expect(exercise.sets.single.weightKg, 20.25);
      expect(exercise.sets.single.restSeconds, 30);
      expect(
        (await local.readRecords())[item.id]?.state,
        WorkoutSyncState.confirmed,
      );
    }
  }

  HealthRecord body(String id, double weight) =>
      HealthRecord.body(id: id, date: '2025-01-13', weightKg: weight);
  Future<void> health(
    SyncBackend target,
    String uid,
    String scope, {
    HealthRecord? add,
    required Map<String, double> expected,
  }) async {
    final local = HealthStore(store(scope), signedIn: true, check: check);
    if (add != null) await local.save(add);
    final service = HealthSync(
      local,
      uid,
      target.workouts as RemoteHealthRecords,
      check: check,
      onAuthorizationFailure: (_) async {},
    );
    expect(await service.synchronize(), HealthSyncStatus.synced);
    final records = (await local.read()).records;
    expect(records.map((record) => record.id), unorderedEquals(expected.keys));
    for (final record in records) {
      expect(record.equivalent(body(record.id, expected[record.id]!)), isTrue);
    }
  }

  try {
    await account.signIn('pilot-a@example.test', 'Synthetic-demo-123');
    final uid = account.currentUid!;
    expect((await account.refreshIdentity(uid)).verified, isTrue);
    expect(await account.fetchAdmission(uid), isTrue);
    final catalog = account as CustomCatalogSource;
    final roster = account as TrainerRosterSource;
    final coaching = account as CoachingWorkspaceSource;
    if (crossPhase == 'android-seed') {
      expect(
        (await catalog.createCustomExercise(uid, expectedExercise, check)).id,
        expectedExercise.id,
      );
      await roster.enableTrainer(uid, check);
      expect(
        await roster.saveClient(
          uid,
          null,
          ClientProfile(id: _clientA, name: 'Synthetic client A'),
          check,
        ),
        isTrue,
      );
      expect(
        await roster.saveClient(
          uid,
          null,
          ClientProfile(id: _clientB, name: 'Synthetic client B'),
          check,
        ),
        isTrue,
      );
    }
    expect(
      (await catalog.readCustomCatalog(uid, check))!.single.id,
      expectedExercise.id,
    );
    final selected = await coaching.openCoachingSubject(uid, _clientA, check);
    final other = await coaching.openCoachingSubject(uid, _clientB, check);
    final clientBackend = (
      environment: backend.environment,
      project: backend.project,
      accounts: account,
      workouts: selected.remote,
    );
    // Actual FlutterFire transactions and durable native/IndexedDB plan
    // stores on the same demo project. Assignment snapshots never change
    // when the reusable template/program is edited on another device.
    final planSource = account as PlanCloudSource;
    final templateLocal = store('template');
    final programLocal = store('program');
    final assignmentLocal = store('assignment');
    final templateLibrary = TemplateStore(
      templateLocal,
      check,
      sync: PlanSync(
        templateLocal,
        store('template-mirror'),
        PlanScope(uid, PlanCollection.template),
        planSource,
        check,
      ),
    );
    final programLibrary = ProgramStore(
      programLocal,
      assignmentLocal,
      trainerUid: uid,
      clientId: _clientA,
      check: check,
      librarySync: PlanSync(
        programLocal,
        store('program-mirror'),
        PlanScope(uid, PlanCollection.program),
        planSource,
        check,
      ),
      clientSync: PlanSync(
        assignmentLocal,
        store('assignment-mirror'),
        PlanScope(uid, PlanCollection.assignment, clientId: _clientA),
        planSource,
        check,
      ),
    );
    if (crossPhase == 'android-seed') {
      final planned = WorkoutTemplate(
        id: _templateId,
        name: 'Android plan',
        exercises: [
          WorkoutExercise(
            exerciseId: expectedExercise.id,
            exerciseName: expectedExercise.name,
            sets: [
              WorkoutSet(
                id: newWorkoutId(),
                weightKg: 20.25,
                repetitions: 7.5,
                restSeconds: 30,
              ),
            ],
          ),
        ],
      );
      final program = TrainingProgram(
        id: _programId,
        name: 'Android program',
        days: [ProgramDay(id: _dayId, name: 'Day one', plan: planned)],
      );
      await firestore.disableNetwork();
      try {
        await templateLibrary.save(planned);
        await programLibrary.save(program);
      } finally {
        await firestore.enableNetwork();
      }
      expect((await templateLibrary.read()).single.id, _templateId);
      expect(templateLibrary.syncOutcome, PlanSyncOutcome.confirmed);
      await programLibrary.assign(program);
      expect(programLibrary.libraryOutcome, PlanSyncOutcome.confirmed);
    } else if (crossPhase == 'web') {
      final template = (await templateLibrary.read()).single;
      final program = (await programLibrary.programs()).single;
      expect(template.name, 'Android plan');
      expect(template.exercises.single.sets.single.repetitions, 7.5);
      expect(program.name, 'Android program');
      await firestore.disableNetwork();
      try {
        await templateLibrary.save(
          template.copy(name: 'Web plan'),
          expected: template,
        );
        await programLibrary.save(
          TrainingProgram(
            id: program.id,
            name: 'Web program',
            days: program.days,
          ),
          expected: program,
        );
      } finally {
        await firestore.enableNetwork();
      }
    }
    final plan = (await templateLibrary.read()).single;
    final program = (await programLibrary.programs()).single;
    final assigned = (await programLibrary.assignments()).single;
    expect(templateLibrary.syncOutcome, PlanSyncOutcome.confirmed);
    expect(programLibrary.libraryOutcome, PlanSyncOutcome.confirmed);
    expect(programLibrary.clientOutcome, PlanSyncOutcome.confirmed);
    expect(
      plan.name,
      crossPhase == 'android-seed' ? 'Android plan' : 'Web plan',
    );
    expect(
      program.name,
      crossPhase == 'android-seed' ? 'Android program' : 'Web program',
    );
    expect(assigned.program.name, 'Android program');
    expect(assigned.program.days.single.plan.name, 'Android plan');
    expect(
      assigned
          .program
          .days
          .single
          .plan
          .exercises
          .single
          .sets
          .single
          .repetitions,
      7.5,
    );
    expect(
      await planSource.readPlans(
        PlanScope(uid, PlanCollection.assignment, clientId: _clientB),
        check,
      ),
      isEmpty,
    );
    final clientWeb = assigned.workoutIds[_dayId]!;
    final personal = store('personal');
    final client = store('client');
    await sync(backend, uid, personal);
    await sync(clientBackend, uid, client);
    if (crossPhase == 'android-seed') {
      await verifyHistory(personal, {});
      await verifyHistory(client, {});
      await writeOffline(personal, session(_personalAndroid, 7.5));
      await writeOffline(client, session(_clientAndroid, 4.5));
    } else if (crossPhase == 'web') {
      await verifyHistory(personal, {_personalAndroid: 7.5});
      await verifyHistory(client, {_clientAndroid: 4.5});
      await writeOffline(personal, session(_personalWeb, 6.25));
      await writeOffline(client, session(clientWeb, 3.75));
    }
    await sync(backend, uid, personal);
    await sync(clientBackend, uid, client);
    final afterWeb = crossPhase != 'android-seed';
    await verifyHistory(personal, {
      _personalAndroid: 7.5,
      if (afterWeb) _personalWeb: 6.25,
    });
    await verifyHistory(client, {
      _clientAndroid: 4.5,
      if (afterWeb) clientWeb: 3.75,
    });
    final assignedHistory = await LocalWorkoutRepository(store: client)
        .loadAssignedHistory();
    expect(assigned.completedDays(assignedHistory.completed), afterWeb ? 1 : 0);
    expect(assignedHistory.pendingIds, isEmpty);
    debugPrint('PHASE8 PLAN SYNC $crossPhase PASS');
    await health(
      backend,
      uid,
      'personal-health',
      add: switch (crossPhase) {
        'android-seed' => body(_bodyAndroid, 80.25),
        'web' => body(_bodyWeb, 81.5),
        _ => null,
      },
      expected: {_bodyAndroid: 80.25, if (afterWeb) _bodyWeb: 81.5},
    );
    await health(
      clientBackend,
      uid,
      'client-health',
      add: switch (crossPhase) {
        'android-seed' => body(_clientBodyAndroid, 70.5),
        'web' => body(_clientBodyWeb, 71.25),
        _ => null,
      },
      expected: {_clientBodyAndroid: 70.5, if (afterWeb) _clientBodyWeb: 71.25},
    );
    expect((await other.remote.page(uid, null, check)).workouts, isEmpty);
    expect(
      (await (other.remote as RemoteHealthRecords).healthPage(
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
    expect((await backend.workouts.page(uidB, null, check)).workouts, isEmpty);
    expect(await catalog.readCustomCatalog(uidB, check), isEmpty);
    expect(
      await planSource.readPlans(
        PlanScope(uidB, PlanCollection.template),
        check,
      ),
      isEmpty,
    );
    await expectLater(
      planSource.readPlans(PlanScope(uid, PlanCollection.template), check),
      throwsA(anything),
    );
    await expectLater(
      selected.remote.page(uid, null, check),
      throwsA(anything),
    );
    debugPrint('PHASE7 CROSS PLATFORM $crossPhase PASS');
  } finally {
    await account.signOut();
  }
}
