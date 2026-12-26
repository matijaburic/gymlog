import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gymlog/features/health/health_service.dart';
import 'package:gymlog/core/backend.dart';
import 'package:gymlog/features/health/health_metrics.dart';
import 'package:gymlog/features/health/health_record.dart';
import 'package:gymlog/features/health/health_store.dart';
import 'package:gymlog/features/health/health_sync.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/sync/sync_backend.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';

import 'support/memory_workout_store.dart';
import 'workout_sync_test.dart' show FakeAccounts, FakeRemote;

String id(int value) => value.toRadixString(16).padLeft(32, '0');

HealthRecord body(
  int value, {
  String date = '2025-01-03',
  num? weight = 81.25,
}) => HealthRecord.body(
  id: id(value),
  date: date,
  weightKg: weight,
  bodyFatPercent: 16.5,
  muscleMass: 35.2,
  muscleUnit: MuscleUnit.kg,
  visceralFat: 7,
  waistCm: 82.5,
  notes: 'Synthetic body record',
);

class TestHealthRemote implements RemoteHealthRecords {
  bool enabled = false, failAfterUpload = false, offline = false;
  int creates = 0, pages = 0;
  final data = <String, Map<String, HealthRecord?>>{};
  Completer<void>? hold;
  final entered = Completer<void>();
  @override
  Future<bool> healthCapability(String uid, void Function() check) async {
    check();
    if (offline) throw const BackendFailure(BackendFailureKind.network);
    return enabled;
  }

  @override
  Future<HealthPage> healthPage(
    String uid,
    Object? cursor,
    void Function() check,
  ) async {
    check();
    pages++;
    final rows = (data[uid] ?? {}).entries.toList();
    final offset = cursor == null ? 0 : cursor as int;
    final page = rows.skip(offset).take(2).toList();
    return (
      records: [for (final row in page) (id: row.key, record: row.value)],
      next: page.length == 2 ? offset + 2 : null,
    );
  }

  @override
  Future<UploadResult> uploadHealth(
    String uid,
    HealthRecord record,
    void Function() check,
  ) async {
    check();
    if (!entered.isCompleted) entered.complete();
    await hold?.future;
    check();
    if (!enabled) return UploadResult.deferredSchema;
    final scope = data.putIfAbsent(uid, () => {});
    final existing = scope[record.id];
    if (existing != null) {
      return existing.equivalent(record)
          ? UploadResult.confirmed
          : UploadResult.conflict;
    }
    scope[record.id] = record;
    creates++;
    if (failAfterUpload) {
      failAfterUpload = false;
      throw const BackendFailure(BackendFailureKind.network);
    }
    return UploadResult.confirmed;
  }
}

class SwitchingHealthAuth extends FakeAccounts {
  final events = StreamController<AccountIdentity?>.broadcast();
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
}

void main() {
  test('body and fitness schema keep optional values, units and date-only semantics', () {
    final record = body(1);
    expect(HealthRecord.fromPayload(record.payload).equivalent(record), isTrue);
    expect(
      HealthRecord.fromWire(
        record.toWire('A'),
        'A',
        record.id,
      ).number('weightKg'),
      81.25,
    );
    expect(record.text('visceralUnit'), isNull);
    expect(
      () => HealthRecord.fromWire(record.toWire('A'), 'B', record.id),
      throwsFormatException,
    );
    expect(
      () => HealthRecord.body(id: id(2), date: '2025-02-30'),
      throwsFormatException,
    );
    expect(
      () => HealthRecord.body(id: id(2), date: '2025-01-03', muscleMass: 35),
      throwsFormatException,
    );
    expect(
      () =>
          HealthRecord.body(id: id(2), date: '2025-01-03', bodyFatPercent: 101),
      throwsFormatException,
    );
    expect(
      HealthRecord.body(id: id(2), date: '2025-01-03').number('weightKg'),
      isNull,
    );
    final fitness = HealthRecord.fitness(
      id: id(3),
      date: '2025-01-04',
      testName: 'KF1',
      maxSpeedKmh: 12.5,
      vo2Max: 42.5,
      vo2Source: Vo2Source.estimated,
      durationSeconds: 75,
    );
    expect(fitness.text('vo2Unit'), 'ml/kg/min');
    expect(fitness.text('vo2Source'), 'estimated');
    expect(fitness.number('durationSeconds'), 75);
    expect(fitness.fields.containsKey('weightKg'), isFalse);
    expect(
      HealthRecord.fromPayload(fitness.payload).equivalent(fitness),
      isTrue,
    );
    expect(
      () => HealthRecord.fromMap({...fitness.toMap(), 'vo2Unit': 'unknown'}),
      throwsFormatException,
    );
    expect(
      HealthRecord.fitness(
        id: id(4),
        date: '2025-01-05',
        testName: 'KF1',
      ).number('vo2Max'),
      isNull,
    );
    expect(record.localDate, DateTime(2025, 1, 3));
  });

  test('health local namespaces cannot collide with workout, another UID or project; save is idempotent', () async {
    final stores = <String, MemoryWorkoutStore>{};
    MemoryWorkoutStore store(String key) =>
        stores.putIfAbsent(key, MemoryWorkoutStore.new);
    final a = healthStorageKey('firebase', 'gym', 'A');
    final b = healthStorageKey('firebase', 'gym', 'B');
    final local = healthStorageKey(null, null, null);
    expect(
      {
        a,
        b,
        local,
        accountStorageKey('firebase', 'gym', 'A'),
        healthStorageKey('emulator', 'gym', 'A'),
        healthStorageKey('firebase', 'other', 'A'),
      }.length,
      6,
    );
    final one = HealthStore(store(a), signedIn: true, check: () {});
    final two = HealthStore(store(b), signedIn: true, check: () {});
    final device = HealthStore(store(local), signedIn: false, check: () {});
    await one.save(body(1));
    await one.save(body(1));
    expect((await one.read()).records.length, 1);
    expect((await one.read()).pending, 1);
    expect((await two.read()).records, isEmpty);
    expect((await device.read()).records, isEmpty);
    await device.save(body(2));
    expect((await device.read()).pending, 0);
    expect(
      await LocalWorkoutRepository(
        store: store(accountStorageKey('firebase', 'gym', 'A')),
      ).loadHistory(),
      isEmpty,
    );
    await expectLater(one.save(body(1, weight: 90)), throwsA(isA<Exception>()));
    expect((await one.read()).records.single.number('weightKg'), 81.25);
  });

  test('changes do not compare across units, unknown visceral scale, same-day or missing data', () {
    const weight = HealthMetric('weightKg', 'Weight', 'kg');
    final recent = body(3, date: '2025-01-05', weight: 80);
    final previous = body(2, date: '2025-01-04', weight: 81.25);
    final older = body(1, date: '2025-01-02', weight: 90);
    expect(healthChange(weight, [recent, previous, older]), -1.25);
    expect(
      healthChange(weight, [
        body(9, date: '2025-01-05', weight: 80.1),
        body(8, date: '2025-01-04', weight: 80),
      ]),
      0.1,
    );
    expect(
      healthChange(weight, [
        recent,
        body(4, date: '2025-01-04', weight: null),
        older,
      ]),
      isNull,
    );
    expect(
      healthChange(weight, [recent, body(5, date: '2025-01-05', weight: 88)]),
      isNull,
    );
    final visceral = bodyMetrics([recent])
        .singleWhere((m) => m.key == 'visceralFat');
    expect(visceral.comparable, isFalse);
    expect(healthChange(visceral, [recent, previous]), isNull);
    final musclePercent = HealthRecord.body(
      id: id(5),
      date: '2025-01-06',
      muscleMass: 35,
      muscleUnit: MuscleUnit.percent,
    );
    final kg = bodyMetrics([musclePercent, recent])
        .firstWhere((m) => m.key == 'muscleMass' && m.unit == 'kg');
    expect(healthChange(kg, [musclePercent, recent]), isNull);
  });

  test('paused sync, offline retry after remote commit, fresh recovery and account isolation', () async {
    final remote = TestHealthRemote();
    final store = HealthStore(
      MemoryWorkoutStore(),
      signedIn: true,
      check: () {},
    );
    final sync = HealthSync(
      store,
      'A',
      remote,
      check: () {},
      onAuthorizationFailure: (_) async {},
    );
    await store.save(body(1));
    await store.save(
      HealthRecord.fitness(
        id: id(2),
        date: '2025-01-04',
        testName: 'KF1',
        durationSeconds: 75,
      ),
    );
    expect(await sync.synchronize(), HealthSyncStatus.paused);
    expect(remote.creates, 0);
    expect(remote.pages, 0);
    expect((await store.read()).pending, 2);
    remote.enabled = true;
    remote.failAfterUpload = true;
    expect(await sync.synchronize(), HealthSyncStatus.offline);
    expect(remote.creates, 1);
    expect((await store.read()).pending, 2);
    expect(await sync.synchronize(), HealthSyncStatus.synced);
    expect(remote.creates, 2);
    expect((await store.read()).pending, 0);
    final fresh = HealthStore(
      MemoryWorkoutStore(),
      signedIn: true,
      check: () {},
    );
    final recovery = HealthSync(
      fresh,
      'A',
      remote,
      check: () {},
      onAuthorizationFailure: (_) async {},
    );
    expect(await recovery.synchronize(), HealthSyncStatus.synced);
    expect((await fresh.read()).records.map((r) => r.kind), [
      HealthKind.fitness,
      HealthKind.body,
    ]);
    expect((await fresh.read()).records.last.equivalent(body(1)), isTrue);
    final other = HealthStore(
      MemoryWorkoutStore(),
      signedIn: true,
      check: () {},
    );
    expect(
      await HealthSync(
        other,
        'B',
        remote,
        check: () {},
        onAuthorizationFailure: (_) async {},
      ).synchronize(),
      HealthSyncStatus.synced,
    );
    expect((await other.read()).records, isEmpty);
  });

  test('actual account provider scopes health access and local fallback separately', () async {
    final auth = SwitchingHealthAuth();
    final stores = <String, MemoryWorkoutStore>{};
    final container = ProviderContainer(
      overrides: [
        backendBootstrapProvider.overrideWithValue((
          configured: true,
          backend: (
            environment: 'firebase',
            project: 'synthetic',
            accounts: auth,
            workouts: FakeRemote(),
          ),
        )),
        scopedStoreFactoryProvider.overrideWithValue(
          (scope) => stores.putIfAbsent(scope, MemoryWorkoutStore.new),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await auth.events.close();
    });
    container.read(accountProvider);
    auth.emit('A');
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    final accessA = container.read(workoutAccessProvider)!;
    final listenerA = container.listen(
      healthServiceProvider(accessA),
      (_, _) {},
    );
    addTearDown(listenerA.close);
    final serviceA = listenerA.read();
    await serviceA.save(body(1));
    expect((await serviceA.read()).records.length, 1);
    auth.emit('B');
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    final accessB = container.read(workoutAccessProvider)!;
    final listenerB = container.listen(
      healthServiceProvider(accessB),
      (_, _) {},
    );
    addTearDown(listenerB.close);
    expect((await listenerB.read().read()).records, isEmpty);
    await expectLater(serviceA.read(), throwsA(isA<SyncCancelled>()));
    auth.emit(null);
    await Future<void>.delayed(Duration.zero);
    container.read(accountProvider.notifier).useLocalOnly();
    final local = container.read(workoutAccessProvider)!;
    final listenerLocal = container.listen(
      healthServiceProvider(local),
      (_, _) {},
    );
    addTearDown(listenerLocal.close);
    expect((await listenerLocal.read().read()).records, isEmpty);
    await listenerLocal.read().save(body(2));
    expect((await listenerLocal.read().read()).pending, 0);
    expect(stores[healthStorageKey('firebase', 'synthetic', 'A')], isNotNull);
    expect(stores[healthStorageKey(null, null, null)], isNotNull);
  });

  test('conflicting or malformed remote record retains local payload and is excluded', () async {
    final remote = TestHealthRemote()..enabled = true;
    final storage = MemoryWorkoutStore();
    final local = HealthStore(storage, signedIn: true, check: () {});
    await local.save(body(1));
    remote.data['A'] = {body(1).id: body(1, weight: 90), id(2): null};
    final sync = HealthSync(
      local,
      'A',
      remote,
      check: () {},
      onAuthorizationFailure: (_) async {},
    );
    expect(await sync.synchronize(), HealthSyncStatus.incomplete);
    final snapshot = await local.read();
    expect(snapshot.records, isEmpty);
    expect(snapshot.conflicts, 1);
    expect(snapshot.invalid, 1);
    final saved = (await storage.readRecords())[body(1).id]!;
    expect(HealthRecord.fromPayload(saved.payload!).number('weightKg'), 81.25);
  });

  test(
    'invalid pending health rows do not prevent upload or recovery',
    () async {
      final remote = TestHealthRemote()..enabled = true;
      final storage = MemoryWorkoutStore();
      final local = HealthStore(storage, signedIn: true, check: () {});
      const malformed = '{broken JSON';
      final wrongId = body(7).payload;
      await storage.applyRecords({
        id(1): (
          expected: null,
          next: (
            payload: malformed,
            state: WorkoutSyncState.pending,
            issue: null,
          ),
        ),
        id(2): (
          expected: null,
          next: (
            payload: wrongId,
            state: WorkoutSyncState.pending,
            issue: null,
          ),
        ),
      });
      await local.save(body(3));
      remote.data['A'] = {id(2): body(2), id(4): body(4)};
      final sync = HealthSync(
        local,
        'A',
        remote,
        check: () {},
        onAuthorizationFailure: (_) async {},
      );
      expect(await sync.synchronize(), HealthSyncStatus.incomplete);
      expect(remote.creates, 1);
      expect(remote.data['A']![id(3)]!.equivalent(body(3)), isTrue);
      final rows = await storage.readRecords();
      expect(rows[id(1)]!.payload, malformed);
      expect(rows[id(1)]!.state, WorkoutSyncState.rejected);
      expect(rows[id(2)]!.payload, wrongId);
      expect(rows[id(2)]!.state, WorkoutSyncState.conflict);
      expect(rows[id(3)]!.state, WorkoutSyncState.confirmed);
      expect(rows[id(4)]!.state, WorkoutSyncState.confirmed);
      expect(rows[id(1)]!.issue, 'health-local-invalid');
      expect(rows[id(2)]!.issue, 'health-local-invalid');
      final snapshot = await local.read();
      expect(snapshot.records.map((r) => r.id).toSet(), {id(3), id(4)});
      expect(snapshot.invalid, 1);
      expect(snapshot.conflicts, 1);
      expect(snapshot.pending, 0);
      expect(await sync.synchronize(), HealthSyncStatus.incomplete);
      expect(remote.creates, 1);
      expect((await storage.readRecords())[id(2)]!.payload, wrongId);
    },
  );

  test('late sync after account switch cannot send or apply another account record', () async {
    final remote = TestHealthRemote()
      ..enabled = true
      ..hold = Completer<void>();
    var active = true;
    void check() {
      if (!active) throw const SyncCancelled();
    }

    final store = HealthStore(
      MemoryWorkoutStore(),
      signedIn: true,
      check: check,
    );
    await store.save(body(1));
    final sync = HealthSync(
      store,
      'A',
      remote,
      check: check,
      onAuthorizationFailure: (_) async {},
    );
    final pending = sync.synchronize();
    await remote.entered.future;
    active = false;
    remote.hold!.complete();
    expect(await pending, HealthSyncStatus.incomplete);
    expect(remote.creates, 0);
    await expectLater(store.read(), throwsA(isA<SyncCancelled>()));
  });
}
