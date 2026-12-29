@TestOn('vm')
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/storage/workout_store_codec.dart';
import 'package:gymlog/features/workout/storage/workout_store_native.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Android forwards the reserved-ID absence guard', () async {
    const channel = MethodChannel('com.matijaburic.gymlog/workouts');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'write');
      expect((call.arguments as Map)['requireUnusedRecordId'], 'reserved');
      expect((call.arguments as Map)['scope'], 'synthetic-A');
      return false;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await expectLater(
      createWorkoutStore('synthetic-A').write(
        expected: (revision: 0, id: null, payload: null),
        id: 'reserved',
        draft: 'synthetic',
        requireUnusedRecordId: 'reserved',
      ),
      throwsA(isA<StaleWorkout>()),
    );
  });

  test(
    'Android channel carries the full captured scoped snapshot for import',
    () async {
      const channel = MethodChannel('com.matijaburic.gymlog/workouts');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return false;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final store = createWorkoutStore('synthetic-A');
      const before = (
        payload: 'synthetic original',
        state: WorkoutSyncState.confirmed,
        issue: null,
      );
      const incoming = (
        payload: 'synthetic import',
        state: WorkoutSyncState.pending,
        issue: null,
      );
      final committed = await store.applyRecords(
        {'incoming': (expected: null, next: incoming)},
        expectedSnapshot: {'another-id': before},
      );
      expect(committed, isFalse);
      expect(calls.single.method, 'apply');
      expect(calls.single.arguments, {
        'scope': 'synthetic-A',
        'expectedSnapshot': {'another-id': encodeStoredWorkout(before)},
        'changes': [
          {
            'id': 'incoming',
            'expected': null,
            'next': encodeStoredWorkout(incoming),
          },
        ],
      });

      await store.applyRecords({'incoming': (expected: null, next: incoming)});
      expect(
        (calls.last.arguments as Map).containsKey('expectedSnapshot'),
        isFalse,
      );
    },
  );
}
