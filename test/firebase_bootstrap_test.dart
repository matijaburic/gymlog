@TestOn('vm')
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
// Exercise the real locked FlutterFire platform delegate, not a fake Firestore.
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/sync/firebase_backend.dart';
import 'package:gymlog/features/workout/workout_controller.dart';
import 'package:gymlog/features/workout/workout_session.dart';

import 'support/memory_workout_store.dart';

// A fresh Android installation has no google-services.json and therefore no
// native Firebase apps. Only Core's host calls are replaced by this fixture.
class _EmptyCore implements TestFirebaseCoreHostApi {
  final created = <String>[];

  @override
  Future<List<CoreInitializeResponse>> initializeCore() async => [];

  @override
  Future<CoreInitializeResponse> initializeApp(
    String appName,
    CoreFirebaseOptions options,
  ) async {
    created.add(appName);
    return CoreInitializeResponse(
      name: appName,
      options: options,
      pluginConstants: {},
    );
  }

  @override
  Future<CoreFirebaseOptions> optionsFromResource() async =>
      throw StateError('No native Firebase configuration');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Dart-only Android bootstrap can restore signed-out local history',
    () async {
      final host = _EmptyCore();
      TestFirebaseCoreHostApi.setUp(host);
      addTearDown(() => TestFirebaseCoreHostApi.setUp(null));
      // No production identifiers or network calls.
      const options = FirebaseOptions(
        apiKey: 'synthetic-key',
        appId: '1:1:android:1',
        messagingSenderId: '1',
        projectId: 'synthetic-gymlog-test',
      );
      final disabled = await bootstrapBackend(mode: 'local');
      expect(disabled.configured, isFalse);
      expect(host.created, isEmpty);
      final bootstrap = await bootstrapBackend(
        mode: 'firebase',
        testOptions: options,
      );
      expect(bootstrap.configured, isTrue);
      expect(bootstrap.backend, isNotNull);
      expect(host.created, ['gymlog-firebase', '[DEFAULT]']);
      expect(Firebase.app().options.projectId, options.projectId);
      expect(bootstrap.backend!.project, options.projectId);
      final named = Firebase.app('gymlog-firebase');
      expect(named.options.appId, options.appId);
      expect(
        FirebaseFirestore.instanceFor(app: named).settings.persistenceEnabled,
        isFalse,
      );
      expect(await bootstrap.backend!.accounts.watchIdentity().first, isNull);

      final prior = WorkoutSession(
        id: 'synthetic-session',
        startedAt: DateTime.utc(2020, 1, 1),
        completedAt: DateTime.utc(2020, 1, 1, 1),
        exercises: [
          WorkoutExercise(
            exerciseId: 'bench-press',
            exerciseName: 'Bench press',
            sets: const [WorkoutSet(id: 'set-1', repetitions: 4)],
          ),
        ],
      );
      final store = MemoryWorkoutStore()..seed(prior);
      final before = await store.readRecords();
      final container = ProviderContainer.test(
        overrides: [
          backendBootstrapProvider.overrideWithValue(bootstrap),
          scopedStoreFactoryProvider.overrideWithValue((scope) {
            expect(scope, 'local-only');
            return store;
          }),
        ],
      );
      addTearDown(container.dispose);
      final controller = container.read(accountProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(accountProvider).status, AccountStatus.signedOut);
      expect(container.read(workoutAccessProvider), isNull);
      controller.useLocalOnly();
      expect(container.read(workoutAccessProvider)!.store, same(store));
      final sessions = await container
          .listen(workoutHistoryProvider.future, (_, _) {})
          .read();
      expect(sessions.single.toMap(), prior.toMap());
      expect(await store.readRecords(), before);
    },
  );
}
