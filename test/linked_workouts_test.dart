import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/core/backend.dart';
import 'package:gymlog/features/programs/linked_programs.dart';
import 'package:gymlog/features/programs/linked_workouts.dart';
import 'package:gymlog/features/programs/training_program.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/sync/workout_sync.dart';
import 'package:gymlog/features/sync/workout_wire.dart';
import 'package:gymlog/features/sync/linked_result_proof.dart';
import 'package:gymlog/features/trainer/coaching_link.dart';
import 'package:gymlog/features/trainer/coaching_subject.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_session.dart';

import 'support/memory_workout_store.dart';
import 'workout_sync_test.dart' show FakeAccounts, FakeRemote;
import 'workout_templates_test.dart' show plan;

final _membership = CoachingMembership(
  token: 'a' * 32,
  clientUid: 'client',
  trainerUid: 'coach',
  clientId: 'b' * 32,
  linkedAt: DateTime.utc(2027, 1, 1, 0, 0, 0, 0, 321),
);
final _day = ProgramDay(
  id: 'c' * 32,
  name: 'Synthetic day',
  plan: plan(id: 'd' * 32),
);
final _assignment = AssignedProgram(
  id: 'e' * 32,
  trainerUid: 'coach',
  clientId: _membership.clientId,
  program: TrainingProgram(id: 'f' * 32, name: 'Synthetic', days: [_day]),
  workoutIds: {_day.id: '1' * 32},
);
final _author = (
  trainerUid: 'coach',
  clientId: _membership.clientId,
  clientUid: 'client',
  assignmentId: _assignment.id,
  dayId: _day.id,
);
String get _id => _assignment.workoutIds[_day.id]!;
WorkoutSession _actual(
  String id,
  DateTime date, {
  bool authored = false,
  num reps = 7.5,
}) => WorkoutSession(
  id: id,
  startedAt: date.subtract(const Duration(minutes: 10)),
  completedAt: date,
  linkedAuthor: authored ? _author : null,
  exercises: [
    WorkoutExercise(
      exerciseId: 'bench-press',
      exerciseName: 'Synthetic bench',
      sets: [WorkoutSet(id: 'set', weightKg: 60, repetitions: reps)],
    ),
  ],
);

class FakeLinkedSource implements LinkedWorkoutSource {
  bool offline = false, revoked = false, failAfterCommit = false;
  int creations = 0;
  WorkoutSession? canonical;
  @override
  Future<bool> canExecuteLinkedWorkouts(
    String clientUid,
    void Function() check,
  ) async {
    check();
    return !revoked;
  }

  @override
  Future<List<WorkoutSession>> readLinkedActualHistory(
    String clientUid,
    CoachingMembership membership,
    void Function() check,
  ) async {
    check();
    return [?canonical];
  }

  @override
  Future<LinkedDayTarget> prepareLinkedWorkout(
    String clientUid,
    CoachingMembership membership,
    AssignedProgram assignment,
    String dayId,
    void Function() check,
  ) async {
    check();
    return (
      binding: assignmentDayBinding(assignment, dayId),
      occupied: canonical != null,
      actual: canonical,
    );
  }

  @override
  Future<LinkedActualResult> uploadLinkedActual(
    String clientUid,
    CoachingMembership membership,
    AssignedProgram assignment,
    WorkoutSession session,
    void Function() check,
  ) async {
    check();
    if (offline) throw const BackendFailure(BackendFailureKind.network);
    if (revoked) throw const BackendFailure(BackendFailureKind.access);
    if (canonical != null) {
      return equivalentWorkouts(canonical!, session)
          ? LinkedActualResult.confirmed
          : LinkedActualResult.conflict;
    }
    canonical = decodeLinkedWorkout(
      encodeLinkedWorkout(session),
      uid: membership.trainerUid,
      clientId: membership.clientId,
      id: session.id,
    );
    creations++;
    if (failAfterCommit) throw const BackendFailure(BackendFailureKind.network);
    return LinkedActualResult.confirmed;
  }
}

void main() {
  test(
    'v6 strict actor/subject/wire round trip and no legacy mutation path',
    () {
      final actual = _actual(_id, DateTime.utc(2027), authored: true);
      final encoded = encodeLinkedWorkout(actual);
      expect(encoded['schemaVersion'], 6);
      expect((encoded['actual'] as Map)['schemaVersion'], 2);
      final result = decodeLinkedWorkout(
        encoded,
        uid: 'coach',
        clientId: _membership.clientId,
        id: _id,
      );
      expect(equivalentWorkouts(actual, result), isTrue);
      expect(result.linkedAuthor, _author);
      expect(
        () => decodeLinkedWorkout(
          {...encoded, 'recordedByUid': 'coach'},
          uid: 'coach',
          clientId: _membership.clientId,
          id: _id,
        ),
        throwsFormatException,
      );
      expect(
        () => decodeLinkedWorkout(
          encoded,
          uid: 'coach',
          clientId: '9' * 32,
          id: _id,
        ),
        throwsFormatException,
      );
      expect(
        () => decodeWorkout(encoded, uid: 'coach', id: _id),
        throwsFormatException,
      );
      expect(() => encodeWorkout(actual, 'coach'), throwsFormatException);
      expect(
        () => encodeDeletedWorkout(actual, 'coach'),
        throwsFormatException,
      );
      expect(() => revisedWorkout(actual, actual), throwsFormatException);
      expect(
        () => decodeDeletionIntent(
          jsonEncode(actual.toMap()),
          uid: 'coach',
          id: _id,
        ),
        throwsFormatException,
      );
    },
  );

  test('proof root preserves all 250 sets and 50 exercises with exact metadata, v6 normalizes only integral numbers', () {
    final date = DateTime.utc(2027);
    final actual = WorkoutSession(
      id: _id,
      startedAt: date,
      completedAt: date,
      linkedAuthor: _author,
      notes: 'Synthetic',
      exercises: List.generate(
        50,
        (e) => WorkoutExercise(
          exerciseId: 'exercise-$e',
          exerciseName: 'Vježba $e',
          sets: List.generate(
            5,
            (n) => WorkoutSet(
              id: 'set-$e-$n',
              weightKg: 55.5,
              repetitions: 8.5,
              durationSeconds: 75,
              restSeconds: 30,
              notes: 'Synthetic note',
            ),
          ),
        ),
      ),
    );
    final wire = encodeLinkedWorkout(actual);
    final proof = LinkedResultProof.build(wire);
    final byId = {for (final n in proof.nodes) n.id: n};
    final root = byId[proof.rootId]!;
    expect(root.fields['actorUid'], 'client');
    expect(root.fields['values'], (wire['actual'] as Map)['exercises']);
    expect(root.fields['setIds'], hasLength(250));
    expect((root.fields['setIds'] as List).toSet(), hasLength(250));
    expect(root.fields['exerciseIds'], hasLength(50));
    expect(root.fields['advanced'], isTrue);
    expect(root.fields['fraction'], isTrue);
    for (final n in proof.nodes) {
      for (final k in ['left', 'right']) {
        final child = n.fields[k];
        if (child != null) expect(byId[child]!.level, lessThan(n.level));
      }
    }
    final mutated = jsonDecode(jsonEncode(wire)) as Map<String, Object?>;
    final nested = mutated['actual'] as Map<String, Object?>;
    final set = ((nested['exercises'] as List).first as Map)['sets'][0] as Map;
    set['durationSeconds'] = 75.0;
    set['restSeconds'] = 30.0;
    expect(
      equivalentWorkouts(
        actual,
        decodeLinkedWorkout(
          mutated,
          uid: 'coach',
          clientId: _membership.clientId,
          id: _id,
        ),
      ),
      isTrue,
    );
    set['durationSeconds'] = 75.5;
    expect(
      () => decodeLinkedWorkout(
        mutated,
        uid: 'coach',
        clientId: _membership.clientId,
        id: _id,
      ),
      throwsFormatException,
    );
  });

  test('oversized linked measurement remains editable instead of becoming immutable pending', () async {
    final store = MemoryWorkoutStore()
      ..completionState = WorkoutSyncState.pending;
    final queue = LinkedWorkoutQueue(_membership, store);
    final source = FakeLinkedSource();
    final target = await source.prepareLinkedWorkout(
      'client',
      _membership,
      _assignment,
      _day.id,
      () {},
    );
    var d = await queue.start(_assignment, _day, target, () {});
    d = await queue.repository.save(
      d,
      d.draft!.withExercises([
        WorkoutExercise(
          exerciseId: 'bench-press',
          exerciseName: 'Bench press',
          sets: [WorkoutSet(id: 'set', repetitions: 8.5, notes: 'ž' * 3000)],
        ),
      ]),
    );
    await expectLater(
      queue.repository.finish(d),
      throwsA(isA<InvalidWorkout>()),
    );
    expect(
      (await queue.resume())
          .draft!
          .session
          .exercises
          .single
          .sets
          .single
          .repetitions,
      8.5,
    );
    expect(await queue.records(), isEmpty);
  });

  test('durable actor-only draft, exact scope recovery, blank planned actual, offline sync, idempotent lost acknowledgment and conflict', () async {
    final store = MemoryWorkoutStore()
      ..completionState = WorkoutSyncState.pending;
    final indexStore = MemoryWorkoutStore();
    final index = LinkedWorkspaceIndex(indexStore, 'client');
    final queue = LinkedWorkoutQueue(_membership, store);
    final source = FakeLinkedSource();
    await index.remember(_membership);
    await index.remember(_membership);
    expect((await index.read()).single.linkedAt, _membership.linkedAt);
    expect(
      linkedWorkoutKey('demo', 'project', _membership),
      isNot(linkedWorkoutKey('demo', 'other', _membership)),
    );
    final target = await source.prepareLinkedWorkout(
      'client',
      _membership,
      _assignment,
      _day.id,
      () {},
    );
    var snapshot = await queue.start(_assignment, _day, target, () {});
    expect(
      snapshot.draft!.session.exercises.every((e) => e.sets.isEmpty),
      isTrue,
    );
    final restarted = LinkedWorkoutQueue(_membership, store);
    expect((await restarted.resume()).draft!.session.linkedAuthor, _author);
    snapshot = await queue.repository.save(
      snapshot,
      snapshot.draft!.withExercises([
        WorkoutExercise(
          exerciseId: 'bench-press',
          exerciseName: 'Synthetic bench',
          sets: [
            const WorkoutSet(id: 'measure', weightKg: 55, repetitions: 7.5),
          ],
        ),
      ]),
    );
    expect(snapshot.draft!.session.linkedAuthor, _author);
    snapshot = await queue.repository.save(
      snapshot,
      snapshot.draft!.withCompletedSetIds(['measure']),
    );
    expect((await restarted.resume()).draft!.completedSetIds, {'measure'});
    await queue.repository.finish(snapshot);
    expect((await restarted.resume()).draft, isNull);
    expect((await restarted.records())[_id]!.state, WorkoutSyncState.pending);
    expect(
      jsonDecode((await restarted.records())[_id]!.payload!) as Map,
      isNot(contains('completedSetIds')),
    );
    source.offline = true;
    await expectLater(
      restarted.syncOne(_id, _assignment, source, () {}),
      throwsA(isA<BackendFailure>()),
    );
    expect((await restarted.records())[_id]!.state, WorkoutSyncState.pending);
    source.offline = false;
    source.failAfterCommit = true;
    await expectLater(
      restarted.syncOne(_id, _assignment, source, () {}),
      throwsA(isA<BackendFailure>()),
    );
    expect(source.creations, 1);
    expect((await restarted.records())[_id]!.state, WorkoutSyncState.pending);
    source.failAfterCommit = false;
    expect(
      await restarted.syncOne(_id, _assignment, source, () {}),
      LinkedActualResult.confirmed,
    );
    expect(source.creations, 1);
    expect((await restarted.records())[_id]!.state, WorkoutSyncState.confirmed);
    await expectLater(
      restarted.start(_assignment, _day, target, () {}),
      throwsA(isA<StaleWorkout>()),
    );
    final other = MemoryWorkoutStore()
      ..completionState = WorkoutSyncState.pending;
    final otherQueue = LinkedWorkoutQueue(_membership, other);
    other.seed(_actual(_id, DateTime.utc(2027), authored: true, reps: 9));
    expect(
      await otherQueue.syncOne(_id, _assignment, source, () {}),
      LinkedActualResult.conflict,
    );
    final retained = (await otherQueue.records())[_id]!;
    expect(retained.state, WorkoutSyncState.conflict);
    expect(
      decodeLocalWorkout(retained.payload!)
          .exercises
          .single
          .sets
          .single
          .repetitions,
      9,
    );
    expect(source.creations, 1);
  });

  test('upgraded trainer canonical winner and atomic quarantine across page boundary', () async {
    final store = MemoryWorkoutStore()
      ..completionState = WorkoutSyncState.pending;
    final date = DateTime.utc(2027, 1, 1);
    final competing = _actual(_id, date, reps: 12);
    store.seed(competing);
    final auth = FakeAccounts()..uid = 'coach';
    final remote = FakeRemote();
    final canonical = _actual(_id, date, authored: true);
    remote.data['coach'] = {
      for (var n = 0; n < 50; n++)
        (n + 100).toRadixString(16).padLeft(32, '0'): _actual(
          (n + 100).toRadixString(16).padLeft(32, '0'),
          date.add(Duration(minutes: n + 1)),
          reps: 8,
        ),
      _id: canonical,
      '9' * 32: _actual(
        '9' * 32,
        date.subtract(const Duration(minutes: 1)),
        reps: 3,
      ),
    };
    final access = WorkoutAccess(
      store,
      uid: 'coach',
      coaching: CoachingSubject(
        trainerUid: 'coach',
        clientId: _membership.clientId,
        name: 'Synthetic',
      ),
    );
    final sync = WorkoutSync(access, (
      environment: 'demo',
      project: 'demo',
      accounts: auth,
      workouts: remote,
    ), authorizationFailed: (_) async {});
    addTearDown(sync.dispose);
    await sync.request(reconcile: true, deliberate: true);
    final rows = await store.readRecords();
    expect(rows[_id]!.state, WorkoutSyncState.confirmed);
    expect(decodeLocalWorkout(rows[_id]!.payload!).linkedAuthor, _author);
    final quarantine = rows.entries
        .where((e) => e.key.startsWith('@linked-conflict:'))
        .single
        .value;
    expect(quarantine.issue, 'local-invalid');
    expect(
      jsonDecode(quarantine.payload!)['payload'],
      jsonEncode(competing.toMap()),
    );
    final repo = LocalWorkoutRepository(store: store);
    expect(await repo.loadHistory(), hasLength(52));
    expect(
      (await repo.loadAssignedHistory()).completed.where((w) => w.id == _id),
      hasLength(1),
    );
    expect(remote.pages, greaterThanOrEqualTo(2));
    expect(remote.created, 0);
    expect(remote.deletions, 0);
    await sync.request(reconcile: true, deliberate: true);
    expect(
      (await store.readRecords()).entries.where(
        (e) => e.key.startsWith('@linked-conflict:'),
      ),
      hasLength(1),
    );
    await expectLater(
      repo.deleteCompleted(canonical, sync: true, check: () {}),
      throwsA(isA<InvalidWorkout>()),
    );
  });
}
