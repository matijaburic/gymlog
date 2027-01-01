import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/core/backend.dart';
import 'package:gymlog/features/programs/plan_sync.dart';
import 'package:gymlog/features/programs/program_store.dart';
import 'package:gymlog/features/programs/template_store.dart';
import 'package:gymlog/features/programs/training_program.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/workout_session.dart';

import 'support/memory_workout_store.dart';
import 'workout_templates_test.dart' show plan;

class FakePlans implements PlanCloudSource {
  final rows = <(String, PlanCollection, String?), Map<String, CloudPlan>>{};
  bool enabled = true;
  bool offline = false;
  bool denied = false;
  int writes = 0;
  Completer<void>? readBarrier;
  VoidCallback? beforeWrite;

  Map<String, CloudPlan> forScope(PlanScope s) =>
      rows.putIfAbsent((s.ownerUid, s.kind, s.clientId), () => {});

  @override
  Future<List<CloudPlan>?> readPlans(
    PlanScope scope,
    void Function() check,
  ) async {
    check();
    await readBarrier?.future;
    check();
    if (denied) throw const BackendFailure(BackendFailureKind.access);
    if (offline) throw const BackendFailure(BackendFailureKind.network);
    return enabled ? forScope(scope).values.toList() : null;
  }

  @override
  Future<CloudPlan> writePlan(
    PlanScope scope, {
    required CloudPlan? expected,
    required String id,
    required String payload,
    required void Function() check,
  }) async {
    check();
    if (denied) throw const BackendFailure(BackendFailureKind.access);
    if (!enabled) throw const CloudPlanDisabled();
    if (offline) throw const BackendFailure(BackendFailureKind.network);
    final records = forScope(scope);
    beforeWrite?.call();
    if (records[id] != expected ||
        (scope.kind == PlanCollection.assignment && expected != null)) {
      throw const CloudPlanConflict();
    }
    final result = (
      id: id,
      revision: (expected?.revision ?? 0) + 1,
      payload: payload,
    );
    records[id] = result;
    writes++;
    return result;
  }
}

typedef VoidCallback = void Function();
String id(String x) => x * 32;

void main() {
  test(
    'known offline access returns immediately without calling the cloud',
    () async {
      final cloud = FakePlans();
      final barrier = cloud.readBarrier = Completer<void>();
      final local = MemoryWorkoutStore();
      final sync = PlanSync(
        local,
        MemoryWorkoutStore(),
        PlanScope('coach', PlanCollection.template),
        cloud,
        () {},
        canAttempt: () => false,
      );
      final library = TemplateStore(local, () {}, sync: sync);
      await library.save(plan(id: id('a')));
      expect(await library.read(), hasLength(1));
      expect(sync.outcome, PlanSyncOutcome.pending);
      expect(barrier.isCompleted, isFalse);
      expect(cloud.writes, 0);
    },
  );

  test('two devices sync templates, archived state, fractional values and existing local-only edits', () async {
    final cloud = FakePlans();
    final scope = PlanScope('coach', PlanCollection.template);
    final a = MemoryWorkoutStore(), b = MemoryWorkoutStore();
    final ma = MemoryWorkoutStore(), mb = MemoryWorkoutStore();
    final sa = TemplateStore(
      a,
      () {},
      sync: PlanSync(a, ma, scope, cloud, () {}),
    );
    final sb = TemplateStore(
      b,
      () {},
      sync: PlanSync(b, mb, scope, cloud, () {}),
    );
    final original = plan(id: id('a'));
    await sa.save(original);
    expect((await sa.read()).single.name, original.name);
    expect(sa.syncOutcome, PlanSyncOutcome.confirmed);
    expect(
      (await sb.read()).single.exercises.first.sets.first.repetitions,
      7.5,
    );
    expect(
      (await sb.read()).single.exercises.last.sets.first.durationSeconds,
      75,
    );
    await sb.save(original.copy(archived: true), expected: original);
    await sb.read();
    expect((await sa.read()).single.archived, isTrue);
    final saved = (await sa.read()).single;
    await TemplateStore(
      a,
      () {},
    ).save(saved.copy(name: 'Older local app'), expected: saved);
    await sa.read();
    expect((await sb.read()).single.name, 'Older local app');
    expect(cloud.writes, 3);
    expect(
      cloud.forScope(PlanScope('other', PlanCollection.template)),
      isEmpty,
    );
  });

  test('offline divergent updates preserve both copies and never silently overwrite', () async {
    final cloud = FakePlans();
    final scope = PlanScope('coach', PlanCollection.template);
    final a = MemoryWorkoutStore(), b = MemoryWorkoutStore();
    final sa = TemplateStore(
      a,
      () {},
      sync: PlanSync(a, MemoryWorkoutStore(), scope, cloud, () {}),
    );
    final sb = TemplateStore(
      b,
      () {},
      sync: PlanSync(b, MemoryWorkoutStore(), scope, cloud, () {}),
    );
    final original = plan(id: id('a'));
    await sa.save(original);
    await sa.read();
    await sb.read();
    cloud.offline = true;
    await sa.save(original.copy(name: 'Offline A'), expected: original);
    expect((await sa.read()).single.name, 'Offline A');
    expect(sa.syncOutcome, PlanSyncOutcome.pending);
    cloud.offline = false;
    await sb.save(original.copy(name: 'Online B'), expected: original);
    await sb.read();
    final remote = cloud.forScope(scope)[original.id];
    expect((await sa.read()).single.name, 'Offline A');
    expect(sa.syncOutcome, PlanSyncOutcome.conflict);
    expect(cloud.forScope(scope)[original.id], remote);
    expect((await sb.read()).single.name, 'Online B');
    expect(cloud.writes, 2);
    expect(await sa.read(), hasLength(1));
    expect(cloud.writes, 2);
  });

  test('lost local mirror acknowledgment recovers idempotently; default-off remains local', () async {
    final cloud = FakePlans()..enabled = false;
    final scope = PlanScope('coach', PlanCollection.template);
    final a = MemoryWorkoutStore(), meta = MemoryWorkoutStore();
    final original = plan(id: id('a'));
    final sa = TemplateStore(
      a,
      () {},
      sync: PlanSync(a, meta, scope, cloud, () {}),
    );
    await sa.save(original);
    expect((await sa.read()).single.name, original.name);
    expect(sa.syncOutcome, PlanSyncOutcome.localOnly);
    expect(cloud.writes, 0);
    cloud.enabled = true;
    meta.failAcknowledgment = true;
    await sa.read();
    expect(sa.syncOutcome, PlanSyncOutcome.pending);
    expect(cloud.writes, 1);
    meta.failAcknowledgment = false;
    final recovered = TemplateStore(
      a,
      () {},
      sync: PlanSync(a, meta, scope, cloud, () {}),
    );
    await recovered.read();
    expect(recovered.syncOutcome, PlanSyncOutcome.confirmed);
    expect(cloud.writes, 1);
  });

  test(
    'server CAS conflict and revoked activation never redirect writes',
    () async {
      final cloud = FakePlans();
      final scope = PlanScope('coach', PlanCollection.template);
      final a = MemoryWorkoutStore();
      final meta = MemoryWorkoutStore();
      var active = true;
      void check() {
        if (!active) throw StateError('retired');
      }

      final sync = PlanSync(a, meta, scope, cloud, check);
      final store = TemplateStore(a, check, sync: sync);
      final original = plan(id: id('a'));
      await store.save(original);
      final rival = original.copy(name: 'Other device');
      cloud.beforeWrite = () {
        cloud.forScope(scope)[original.id] = (
          id: original.id,
          revision: 1,
          payload: canonicalPlanPayload(
            scope,
            original.id,
            jsonEncode(rival.toMap()),
          ),
        );
      };
      expect((await store.read()).single.name, original.name);
      expect(sync.outcome, PlanSyncOutcome.conflict);
      cloud.beforeWrite = null;
      final barrier = cloud.readBarrier = Completer<void>();
      final running = sync.reconcile();
      final rejection = expectLater(running, throwsStateError);
      active = false;
      barrier.complete();
      await rejection;
      expect(cloud.writes, 0);
      expect(await meta.readRecords(), isEmpty);
    },
  );

  test('program and immutable assignments restore only into matching client, completion is actual history', () async {
    final cloud = FakePlans();
    final scope = PlanScope('coach', PlanCollection.program);
    final clientScope = PlanScope(
      'coach',
      PlanCollection.assignment,
      clientId: id('c'),
    );
    final a = MemoryWorkoutStore(), b = MemoryWorkoutStore();
    final ca = MemoryWorkoutStore(), cb = MemoryWorkoutStore();
    final pa = ProgramStore(
      a,
      ca,
      trainerUid: 'coach',
      clientId: id('c'),
      check: () {},
      librarySync: PlanSync(a, MemoryWorkoutStore(), scope, cloud, () {}),
      clientSync: PlanSync(ca, MemoryWorkoutStore(), clientScope, cloud, () {}),
    );
    final pb = ProgramStore(
      b,
      cb,
      trainerUid: 'coach',
      clientId: id('c'),
      check: () {},
      librarySync: PlanSync(b, MemoryWorkoutStore(), scope, cloud, () {}),
      clientSync: PlanSync(cb, MemoryWorkoutStore(), clientScope, cloud, () {}),
    );
    final program = TrainingProgram(
      id: id('p').replaceAll('p', 'f'),
      name: 'Plan',
      days: [
        ProgramDay(
          id: id('d'),
          name: 'Day',
          plan: plan(id: id('a')),
        ),
      ],
    );
    await pa.save(program);
    final assignment = await pa.assign(program);
    await pa.assignments();
    final restored = (await pb.assignments()).single;
    expect(restored.id, assignment.id);
    expect(restored.completedDays([]), 0);
    final completed = WorkoutSession(
      id: restored.workoutIds.values.single,
      startedAt: DateTime.utc(2026),
      completedAt: DateTime.utc(2026, 1, 1, 1),
    );
    expect(restored.completedDays([completed]), 1);
    final revised = TrainingProgram(
      id: program.id,
      name: 'Updated',
      days: program.days,
    );
    await pa.save(revised, expected: program);
    await pa.programs();
    final remoteProgram = (await pb.programs()).single;
    expect(remoteProgram.name, 'Updated');
    final editedOnB = TrainingProgram(
      id: remoteProgram.id,
      name: 'Edited on second device',
      days: remoteProgram.days,
    );
    await pb.save(editedOnB, expected: remoteProgram);
    await pb.programs();
    expect((await pa.programs()).single.name, 'Edited on second device');
    await expectLater(
      pb.save(revised, expected: remoteProgram),
      throwsA(isA<StaleWorkout>()),
    );
    expect((await pb.assignments()).single.program.name, 'Plan');
    final otherClient = MemoryWorkoutStore();
    final other = PlanSync(
      otherClient,
      MemoryWorkoutStore(),
      PlanScope('coach', PlanCollection.assignment, clientId: id('b')),
      cloud,
      () {},
    );
    expect(await other.reconcile(), PlanSyncOutcome.confirmed);
    expect(await otherClient.readRecords(), isEmpty);
    expect(
      () => canonicalPlanPayload(
        other.scope,
        restored.id,
        jsonEncode(restored.toMap()),
      ),
      throwsFormatException,
    );
  });

  test(
    'authoritative denial persists across offline retry, recreation and scopes',
    () async {
      final cloud = FakePlans();
      final local = MemoryWorkoutStore(), mirror = MemoryWorkoutStore();
      final subject = PlanScope(
        'coach',
        PlanCollection.assignment,
        clientId: id('c'),
      );
      final program = TrainingProgram(
        id: id('f'),
        name: 'Plan',
        days: [
          ProgramDay(
            id: id('d'),
            name: 'Day',
            plan: plan(id: id('a')),
          ),
        ],
      );
      final programs = MemoryWorkoutStore();
      var denied = 0;
      ProgramStore make({bool online = true}) => ProgramStore(
        programs,
        local,
        trainerUid: 'coach',
        clientId: id('c'),
        check: () {},
        clientSync: PlanSync(
          local,
          mirror,
          subject,
          cloud,
          () {},
          canAttempt: () => online,
          authorizationFailed: (_) async {
            denied++;
          },
        ),
      );
      final initial = make();
      await initial.save(program);
      await initial.assign(program);
      final original = await initial.assignments();
      final stored = await local.readRecords();
      cloud.denied = true;
      await expectLater(initial.assignments(), throwsA(isA<BackendFailure>()));
      expect(denied, 1);
      cloud.denied = false;
      cloud.offline = true;
      await expectLater(
        initial.assignments(),
        throwsA(isA<PlanAccessBlocked>()),
      );
      await expectLater(
        make().assignments(),
        throwsA(isA<PlanAccessBlocked>()),
      );
      await expectLater(
        make(online: false).assignments(),
        throwsA(isA<PlanAccessBlocked>()),
      );
      await expectLater(
        make().assign(program),
        throwsA(isA<PlanAccessBlocked>()),
      );
      expect(await local.readRecords(), stored);
      expect(denied, 1);
      final otherLocal = MemoryWorkoutStore();
      final other = PlanSync(
        otherLocal,
        MemoryWorkoutStore(),
        PlanScope('other', PlanCollection.assignment, clientId: id('c')),
        cloud,
        () {},
      );
      expect(await other.reconcile(), PlanSyncOutcome.pending);
      final otherSubject = PlanSync(
        otherLocal,
        MemoryWorkoutStore(),
        PlanScope('coach', PlanCollection.assignment, clientId: id('b')),
        cloud,
        () {},
      );
      expect(await otherSubject.reconcile(), PlanSyncOutcome.pending);
      cloud.offline = false;
      cloud.enabled = false;
      await expectLater(
        make().assignments(),
        throwsA(isA<PlanAccessBlocked>()),
      );
      cloud.enabled = true;
      expect((await make().assignments()).single.id, original.single.id);
      expect(await local.readRecords(), stored);
      expect(cloud.writes, 1);
    },
  );

  test(
    'write-time rollout disable does not create authorization denial',
    () async {
      final cloud = FakePlans();
      final local = MemoryWorkoutStore(), mirror = MemoryWorkoutStore();
      final sync = PlanSync(
        local,
        mirror,
        PlanScope('coach', PlanCollection.template),
        cloud,
        () {},
      );
      final library = TemplateStore(local, () {}, sync: sync);
      await library.save(plan(id: id('a')));
      cloud.beforeWrite = () => throw const CloudPlanDisabled();
      expect(await library.read(), hasLength(1));
      expect(sync.outcome, PlanSyncOutcome.localOnly);
      expect(await mirror.readRecords(), isEmpty);
      cloud.beforeWrite = null;
      expect(await library.read(), hasLength(1));
      expect(sync.outcome, PlanSyncOutcome.confirmed);
    },
  );

  test('malformed remote payload cannot replace local data; explicit access denial is not offline success', () async {
    final cloud = FakePlans();
    final scope = PlanScope('coach', PlanCollection.template);
    final store = MemoryWorkoutStore();
    final sync = PlanSync(store, MemoryWorkoutStore(), scope, cloud, () {});
    final template = plan(id: id('a'));
    await TemplateStore(store, () {}).save(template);
    cloud.forScope(scope)[template.id] = (
      id: template.id,
      revision: 1,
      payload: '{"id":"x"}',
    );
    expect(await sync.reconcile(), PlanSyncOutcome.conflict);
    expect(
      (await TemplateStore(store, () {}).read()).single.name,
      template.name,
    );
    cloud.denied = true;
    await expectLater(sync.reconcile(), throwsA(isA<BackendFailure>()));
  });
}
