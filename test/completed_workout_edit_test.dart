import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gymlog/core/backend.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:gymlog/features/history/history_workout_summary.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/sync/sync_backend.dart';
import 'package:gymlog/features/sync/workout_sync.dart';
import 'package:gymlog/features/sync/workout_wire.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/workout_draft.dart';
import 'package:gymlog/features/workout/workout_edit_intent.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_session.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_workout_store.dart';
import 'workout_sync_test.dart' show FakeAccounts, FakeRemote;
import 'widget_test.dart' show openApp, tapVisible, input;

final _date = DateTime.utc(2025, 1, 2, 12);
WorkoutSession original() => WorkoutSession(
  id: 'a' * 32,
  startedAt: _date.subtract(const Duration(minutes: 10)),
  completedAt: _date,
  notes: 'Synthetic imported original',
  exercises: [
    WorkoutExercise(
      exerciseId: 'bench-press',
      exerciseName: 'Bench press',
      notes: 'Synthetic source',
      sets: const [
        WorkoutSet(id: 'a', weightKg: 50, repetitions: 5.5),
        WorkoutSet(id: 'b', weightKg: 50, repetitions: 7),
      ],
    ),
  ],
);
WorkoutDraft proposal(WorkoutSession base, num reps) => WorkoutDraft(
  WorkoutSession(
    id: base.id,
    startedAt: base.startedAt,
    notes: base.notes,
    exercises: [
      WorkoutExercise(
        exerciseId: 'bench-press',
        exerciseName: 'Bench press',
        notes: 'Synthetic source',
        sets: [
          WorkoutSet(id: 'a', weightKg: 50, repetitions: reps),
          const WorkoutSet(id: 'b', weightKg: 50, repetitions: 7),
        ],
      ),
    ],
  ),
);
void check() {}

WorkoutSync syncFor(
  MemoryWorkoutStore store,
  FakeAccounts accounts,
  FakeRemote remote,
) => WorkoutSync(WorkoutAccess(store, uid: 'A'), (
  environment: 'emulator',
  project: 'demo-gymlog',
  accounts: accounts,
  workouts: remote,
), authorizationFailed: (_) async {});

class EditRemote extends FakeRemote implements RemoteWorkoutEdits {
  bool editingEnabled = false;
  int edits = 0;
  @override
  Future<EditResult> editWorkout(
    String uid,
    WorkoutSession base,
    WorkoutSession revised, {
    required bool allowCreate,
    required void Function() check,
  }) async {
    check();
    if (tombstones[uid]?.containsKey(base.id) ?? false) {
      return (kind: EditResultKind.deleted, remote: null);
    }
    final rows = data.putIfAbsent(uid, () => {});
    final previous = rows[base.id];
    if (previous != null && equivalentWorkouts(previous, revised)) {
      return (kind: EditResultKind.confirmed, remote: previous);
    }
    if ((rows.containsKey(base.id) &&
            (previous == null || !equivalentWorkouts(previous, base))) ||
        (!rows.containsKey(base.id) && !allowCreate)) {
      return (kind: EditResultKind.conflict, remote: previous);
    }
    if (!editingEnabled) {
      return (kind: EditResultKind.deferred, remote: previous);
    }
    rows[base.id] = decodeWorkout(
      encodeWorkout(revised, uid),
      uid: uid,
      id: base.id,
    );
    edits++;
    return (kind: EditResultKind.confirmed, remote: revised);
  }
}

class SwitchingAccounts extends FakeAccounts {
  final identities = StreamController<AccountIdentity?>.broadcast();
  @override
  Stream<AccountIdentity?> watchIdentity() => identities.stream;
  void emit(String uid) {
    this.uid = uid;
    identities.add((uid: uid, email: '$uid@example.test', verified: true));
  }
}

void main() {
  test('local editing preserves date, identity, exact original, active draft and fractional measurements', () async {
    final base = original();
    final store = MemoryWorkoutStore()..seed(base);
    final repo = LocalWorkoutRepository(store: store);
    await repo.start(await repo.loadDraft());
    final active = await store.readDraft();
    await repo.editCompleted(
      base,
      proposal(base, 8.25),
      sync: false,
      check: check,
    );
    final first = (await repo.loadHistory()).single;
    expect(first.id, base.id);
    expect(first.startedAt, base.startedAt);
    expect(first.completedAt, base.completedAt);
    expect(first.editRevision, 1);
    expect(first.originalWorkout!.toMap(), base.toMap());
    expect(first.exercises.single.sets.first.repetitions, 8.25);
    expect(await store.readDraft(), active);
    expect(
      decodeWorkout(encodeWorkout(first, 'A'), uid: 'A', id: base.id).toMap(),
      first.toMap(),
    );
    await expectLater(
      repo.editCompleted(base, proposal(base, 9), sync: false, check: check),
      throwsA(isA<StaleWorkout>()),
    );
    await repo.editCompleted(
      first,
      proposal(first, 9.5),
      sync: false,
      check: check,
    );
    final second = (await repo.loadHistory()).single;
    expect(second.editRevision, 2);
    expect(second.originalWorkout!.toMap(), base.toMap());
    expect(second.exercises.single.sets.first.repetitions, 9.5);
    expect(await store.readDraft(), active);
    await repo.editCompleted(
      second,
      proposal(second, 9.5),
      sync: false,
      check: check,
    );
    expect((await repo.loadHistory()).single.editRevision, 2);
  });

  test('pending intent durable, gates default off, exact acknowledgement and fresh recovery', () async {
    final base = original();
    final store = MemoryWorkoutStore()
      ..completionState = WorkoutSyncState.confirmed
      ..seed(base);
    final repo = LocalWorkoutRepository(store: store);
    final auth = FakeAccounts()..uid = 'A';
    final remote = EditRemote()..data['A'] = {base.id: base};
    await repo.editCompleted(
      base,
      proposal(base, 8.25),
      sync: true,
      check: check,
    );
    final pending = (await store.readRecords())[base.id]!;
    expect(pending.state, WorkoutSyncState.editPending);
    expect(
      WorkoutEditIntent.decode(
        jsonDecode(pending.payload!) as Map<String, Object?>,
      ).basePayload,
      jsonEncode(base.toMap()),
    );
    final edited = (await LocalWorkoutRepository(
      store: store,
    ).loadHistory()).single;
    expect(edited.exercises.single.sets.first.repetitions, 8.25);
    final sync = syncFor(store, auth, remote);
    addTearDown(sync.dispose);
    await sync.request(reconcile: true, deliberate: true);
    expect(
      (await store.readRecords())[base.id]!.state,
      WorkoutSyncState.editPending,
    );
    expect(remote.edits, 0);
    remote.editingEnabled = true;
    await sync.request(reconcile: true, deliberate: true);
    expect(
      (await store.readRecords())[base.id]!.state,
      WorkoutSyncState.confirmed,
    );
    expect(remote.edits, 1);
    final fresh = MemoryWorkoutStore();
    final recovery = syncFor(fresh, auth, remote);
    addTearDown(recovery.dispose);
    await recovery.request(reconcile: true, deliberate: true);
    expect(
      (await LocalWorkoutRepository(store: fresh).loadHistory()).single.toMap(),
      edited.toMap(),
    );
  });

  test('conflicting remote revision preserves proposal and excludes it from references; tombstone wins', () async {
    final base = original();
    final store = MemoryWorkoutStore()
      ..completionState = WorkoutSyncState.confirmed
      ..seed(base);
    final repo = LocalWorkoutRepository(store: store);
    final auth = FakeAccounts()..uid = 'A';
    final other = revisedWorkout(
      base,
      WorkoutSession(
        id: base.id,
        startedAt: base.startedAt,
        completedAt: base.completedAt,
        notes: base.notes,
        exercises: proposal(base, 13).session.exercises,
      ),
    );
    final remote = EditRemote()
      ..editingEnabled = true
      ..data['A'] = {base.id: other};
    await repo.editCompleted(
      base,
      proposal(base, 8.25),
      sync: true,
      check: check,
    );
    final sync = syncFor(store, auth, remote);
    addTearDown(sync.dispose);
    await sync.request(reconcile: true, deliberate: true);
    final conflict = (await store.readRecords())[base.id]!;
    expect(conflict.state, WorkoutSyncState.editConflict);
    final intent = WorkoutEditIntent.decode(
      jsonDecode(conflict.payload!) as Map<String, Object?>,
    );
    expect(intent.conflicted, isTrue);
    expect(
      decodeLocalWorkout(intent.nextPayload)
          .exercises
          .single
          .sets
          .first
          .repetitions,
      8.25,
    );
    expect((await repo.loadHistory()).single.toMap(), other.toMap());
    expect(await repo.loadReferenceHistory(), isEmpty);
    expect(remote.edits, 0);
    remote.tombstones['A'] = {base.id: base.completedAt!};
    await sync.request(reconcile: true, deliberate: true);
    expect(await repo.loadHistory(), isEmpty);
    expect(
      (await store.readRecords())[base.id]!.state,
      WorkoutSyncState.deletedQuarantined,
    );
  });

  test('lost local acknowledgment retries idempotently; stale original pages cannot roll back', () async {
    final base = original();
    final store = MemoryWorkoutStore()
      ..completionState = WorkoutSyncState.confirmed
      ..seed(base);
    final repo = LocalWorkoutRepository(store: store);
    final auth = FakeAccounts()..uid = 'A';
    final remote = EditRemote()
      ..editingEnabled = true
      ..data['A'] = {base.id: base};
    await repo.editCompleted(
      base,
      proposal(base, 8.25),
      sync: true,
      check: check,
    );
    final pending = (await store.readRecords())[base.id]!;
    final first = syncFor(store, auth, remote);
    // Simulate process death after server commit before local acknowledgment.
    store.failAcknowledgment = true;
    await first.request(reconcile: true, deliberate: true);
    first.dispose();
    expect((await store.readRecords())[base.id], pending);
    expect(remote.edits, 1);
    store.failAcknowledgment = false;
    remote.editingEnabled = false;
    final resumed = syncFor(store, auth, remote);
    addTearDown(resumed.dispose);
    await resumed.request(reconcile: true, deliberate: true);
    expect(
      (await store.readRecords())[base.id]!.state,
      WorkoutSyncState.confirmed,
    );
    expect(remote.edits, 1);
    remote.data['A']![base.id] = base;
    await resumed.request(reconcile: true, deliberate: true);
    expect((await repo.loadHistory()).single.editRevision, 1);
  });

  test('corrupt intent is hidden without poisoning other local history and retains exact bytes', () async {
    final base = original();
    final store = MemoryWorkoutStore()..seed(base);
    final invalid = 'malformed-edit-bytes';
    await store.applyRecords({
      'b' * 32: (
        expected: null,
        next: (
          payload: invalid,
          state: WorkoutSyncState.editPending,
          issue: null,
        ),
      ),
    });
    final repo = LocalWorkoutRepository(store: store);
    expect((await repo.loadHistory()).single.toMap(), base.toMap());
    final auth = FakeAccounts()..uid = 'A';
    final remote = EditRemote();
    final sync = syncFor(store, auth, remote);
    addTearDown(sync.dispose);
    await sync.request(reconcile: true, deliberate: true);
    final conflict = (await store.readRecords())['b' * 32]!;
    expect(conflict.state, WorkoutSyncState.editConflict);
    expect(conflict.issue, 'local-invalid');
    expect(conflict.payload, invalid);
    expect(remote.edits, 0);
    expect((await repo.loadHistory()).single.toMap(), base.toMap());
  });

  test('editing more than four advanced intervals retains every untouched measurement and original order', () async {
    final base = WorkoutSession(
      id: 'c' * 32,
      startedAt: _date,
      completedAt: _date,
      notes: 'Synthetic imported original',
      exercises: [
        WorkoutExercise(
          exerciseId: 'air-bike',
          exerciseName: 'Air bike',
          notes: 'Synthetic source',
          sets: [
            for (var index = 0; index < 8; index++)
              WorkoutSet(
                id: 'interval-$index',
                durationSeconds: 30 + index,
                restSeconds: 10,
                cadenceRpm: 75.5 + index,
              ),
          ],
        ),
        WorkoutExercise(
          exerciseId: 'farmers-carry',
          exerciseName: 'Farmer carry',
          sets: const [
            WorkoutSet(
              id: 'carry',
              weightKg: 48,
              distanceMeters: 20.25,
              carryKettlebellCount: 2,
              carryLaterality: CarryLaterality.bilateral,
              carryPosition: CarryPosition.overhead,
            ),
          ],
        ),
      ],
    );
    final store = MemoryWorkoutStore()..seed(base);
    final repo = LocalWorkoutRepository(store: store);
    final cardio = base.exercises.first;
    final changed = WorkoutExercise(
      exerciseId: cardio.exerciseId,
      exerciseName: cardio.exerciseName,
      notes: cardio.notes,
      sets: [
        WorkoutSet.fromMap({
          ...cardio.sets.first.toMap(),
          'durationSeconds': 33,
        }),
        ...cardio.sets.skip(1),
      ],
    );
    final draft = WorkoutDraft(
      WorkoutSession(
        id: base.id,
        startedAt: base.startedAt,
        notes: base.notes,
        exercises: [changed, base.exercises.last],
      ),
    );
    await repo.editCompleted(base, draft, sync: false, check: check);
    final updated = (await repo.loadHistory()).single;
    expect(updated.exercises.first.sets.length, 8);
    expect(updated.exercises.first.sets.first.durationSeconds, 33);
    expect(
      updated.exercises.first.sets.skip(1).map((set) => set.toMap()),
      cardio.sets.skip(1).map((set) => set.toMap()),
    );
    expect(updated.exercises.last.toMap(), base.exercises.last.toMap());
    expect(updated.originalWorkout!.toMap(), base.toMap());
    expect(
      decodeWorkout(encodeWorkout(updated, 'A'), uid: 'A', id: base.id).toMap(),
      updated.toMap(),
    );
  });

  test('lost original upload acknowledgment heals after another device edits the exact server original', () async {
    final base = original();
    final a = MemoryWorkoutStore()
      ..completionState = WorkoutSyncState.pending
      ..seed(base);
    final b = MemoryWorkoutStore();
    final authA = FakeAccounts()..uid = 'A';
    final authB = FakeAccounts()..uid = 'A';
    final remote = EditRemote()
      ..fractionalEnabled = true
      ..editingEnabled = true
      ..failAfterCommit = true;
    final first = syncFor(a, authA, remote);
    await first.request(deliberate: true);
    first.dispose();
    expect((await a.readRecords())[base.id]!.state, WorkoutSyncState.pending);
    expect(remote.data['A']![base.id]!.toMap(), base.toMap());
    remote.failAfterCommit = false;
    final second = syncFor(b, authB, remote);
    addTearDown(second.dispose);
    await second.request(reconcile: true, deliberate: true);
    final repoB = LocalWorkoutRepository(store: b);
    await repoB.editCompleted(
      (await repoB.loadHistory()).single,
      proposal(base, 8.25),
      sync: true,
      check: check,
    );
    await second.request(deliberate: true);
    final revised = (await repoB.loadHistory()).single;
    expect(revised.editRevision, 1);
    expect(remote.edits, 1);
    final restarted = syncFor(a, authA, remote);
    addTearDown(restarted.dispose);
    // No explicit reconciliation: the upload retry must request it itself.
    await restarted.request(deliberate: true);
    expect((await a.readRecords())[base.id]!.state, WorkoutSyncState.confirmed);
    final repoA = LocalWorkoutRepository(store: a);
    expect((await repoA.loadHistory()).single.toMap(), revised.toMap());
    expect(
      (await repoA.loadReferenceHistory()).single.toMap(),
      revised.toMap(),
    );
    expect(remote.created, 1);
    expect(remote.edits, 1);
    // The identical ID alone is insufficient. A different original remains
    // a true conflict and cannot overwrite the edited descendant.
    final divergent = WorkoutSession(
      id: base.id,
      startedAt: base.startedAt,
      completedAt: base.completedAt,
      notes: 'Synthetic divergent original',
      exercises: base.exercises,
    );
    final c = MemoryWorkoutStore()
      ..completionState = WorkoutSyncState.pending
      ..seed(divergent);
    final third = syncFor(c, authA, remote);
    addTearDown(third.dispose);
    await third.request(deliberate: true);
    final conflict = (await c.readRecords())[base.id]!;
    expect(conflict.state, WorkoutSyncState.conflict);
    expect(conflict.payload, jsonEncode(divergent.toMap()));
    expect(
      await LocalWorkoutRepository(store: c).loadReferenceHistory(),
      isEmpty,
    );
    expect(remote.data['A']![base.id]!.toMap(), revised.toMap());
  });

  for (final route in ['editor', 'picker', 'removal', 'save']) {
    testWidgets(
      'account switch while $route is open hides old data and prevents cross-account save',
      (tester) async {
        final base = original();
        final a = MemoryWorkoutStore()
          ..completionState = WorkoutSyncState.confirmed
          ..seed(base);
        final b = MemoryWorkoutStore();
        final local = MemoryWorkoutStore();
        final auth = SwitchingAccounts();
        final remote = EditRemote()..data['A'] = {base.id: base};
        addTearDown(auth.identities.close);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(430, 920);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              backendBootstrapProvider.overrideWithValue((
                configured: true,
                backend: (
                  environment: 'emulator',
                  project: 'demo-gymlog',
                  accounts: auth,
                  workouts: remote,
                ),
              )),
              scopedStoreFactoryProvider.overrideWithValue(
                (scope) =>
                    scope == accountStorageKey('emulator', 'demo-gymlog', 'A')
                    ? a
                    : scope == accountStorageKey('emulator', 'demo-gymlog', 'B')
                    ? b
                    : local,
              ),
            ],
            child: const GymLog(),
          ),
        );
        auth.emit('A');
        await tester.pumpAndSettle();
        await tapVisible(
          tester,
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Povijest'),
          ),
        );
        await tapVisible(tester, find.byType(ExpansionTile));
        await tapVisible(tester, find.text('Uredi trening'));
        await tester.enterText(input('1'), '99');
        await tester.pumpAndSettle();
        if (route == 'picker') {
          await tapVisible(tester, find.text('Uredi odabir vježbi'));
          await tester.enterText(input('Pretraži vježbe'), 'Bench press');
          await tester.pumpAndSettle();
          expect(find.text('Potvrdi odabir (1)'), findsOneWidget);
        } else if (route == 'removal') {
          await tapVisible(
            tester,
            find.descendant(
              of: find.byType(Dialog),
              matching: find.text('Bench press'),
            ),
          );
          await tapVisible(tester, find.byTooltip('Ukloni vježbu Bench press'));
          expect(find.text('Ukloniti vježbe?'), findsOneWidget);
          expect(
            find.textContaining('Iz ovih vježbi uklonit će se zapisi'),
            findsOneWidget,
          );
        } else if (route == 'save') {
          await tapVisible(tester, find.text('Spremi trening'));
          expect(find.text('Spremi izmjene'), findsOneWidget);
        }
        auth.emit('B');
        await tester.pumpAndSettle();
        expect(input('1'), findsNothing);
        expect(find.text('Spremi trening'), findsNothing);
        expect(input('Pretraži vježbe'), findsNothing);
        expect(find.textContaining('Potvrdi odabir'), findsNothing);
        expect(find.text('Ukloniti vježbe?'), findsNothing);
        expect(
          find.textContaining('Iz ovih vježbi uklonit će se zapisi'),
          findsNothing,
        );
        expect(find.text('Spremi izmjene'), findsNothing);
        expect(find.text('Bench press'), findsNothing);
        expect(
          (await LocalWorkoutRepository(store: a).loadHistory()).single.toMap(),
          base.toMap(),
        );
        expect(await b.readRecords(), isEmpty);
        expect(await local.readRecords(), isEmpty);
        expect(remote.edits, 0);
      },
    );
  }

  testWidgets(
    'Compact History opens editor, cancel preserves displayed values, save refreshes same workout',
    (tester) async {
      final base = original();
      final store = MemoryWorkoutStore()..seed(base);
      final repo = LocalWorkoutRepository(store: store);
      await repo.start(await repo.loadDraft());
      final active = await store.readDraft();
      await openApp(tester, const Size(390, 844), store: store);
      await tapVisible(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Povijest'),
        ),
      );
      await tapVisible(tester, find.byType(ExpansionTile));
      Finder displayed(String value) => find.descendant(
        of: find.byType(HistoryWorkoutSummary),
        matching: find.text(value),
      );
      expect(displayed('5,5'), findsOneWidget);
      expect(displayed('7'), findsOneWidget);
      await tapVisible(tester, find.text('Uredi trening'));
      expect(input('1'), findsOneWidget);
      expect(
        find.byKey(
          const ValueKey(('completion', 'Označi cijelu vježbu · Bench press')),
        ),
        findsNothing,
      );
      expect(
        find.byKey(
          const ValueKey(('completion', 'Označi seriju 1 · Bench press')),
        ),
        findsNothing,
      );
      await tester.enterText(input('1'), '8,25');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byTooltip('Odustani od izmjena'));
      expect((await repo.loadHistory()).single.toMap(), base.toMap());
      expect(displayed('5,5'), findsOneWidget);
      expect(displayed('8,25'), findsNothing);
      await tapVisible(tester, find.text('Uredi trening'));
      await tester.enterText(input('1'), '8,25');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Spremi trening'));
      await tapVisible(tester, find.text('Spremi izmjene'));
      final edited = (await repo.loadHistory()).single;
      expect(edited.editRevision, 1);
      expect(edited.exercises.single.sets.first.repetitions, 8.25);
      // Exercise the integrated History surface, not just the repository:
      // the compact read-only tiles show the saved revision after refresh.
      if (find.byType(HistoryWorkoutSummary).evaluate().isEmpty) {
        await tapVisible(tester, find.byType(ExpansionTile).first);
      }
      expect(displayed('8,25'), findsOneWidget);
      expect(displayed('5,5'), findsNothing);
      expect(displayed('7'), findsOneWidget);
      expect(await store.readDraft(), active);
      expect(tester.takeException(), isNull);
    },
  );
}
