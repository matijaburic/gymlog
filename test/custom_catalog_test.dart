import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/core/backend.dart';
import 'package:gymlog/features/workout/custom_catalog_service.dart';
import 'package:gymlog/features/workout/custom_catalog_store.dart';
import 'package:gymlog/features/workout/custom_exercise.dart';
import 'package:gymlog/features/workout/exercise.dart';
import 'package:gymlog/features/workout/workout_session.dart';

import 'support/memory_workout_store.dart';

Exercise custom([String name = 'Synthetic interval']) =>
    newCustomExercise(name, MeasurementProfile.cardio, MuscleGroup.fullBody);

class _Remote implements CustomCatalogSource {
  final definitions = <String, Map<String, Exercise>>{};
  bool available = true;
  bool enabled = true;
  @override
  Future<List<Exercise>?> readCustomCatalog(
    String uid,
    void Function() check,
  ) async {
    check();
    if (!available) throw const BackendFailure(BackendFailureKind.network);
    if (!enabled) return null;
    return (definitions[uid] ?? {}).values.toList();
  }

  @override
  Future<Exercise> createCustomExercise(
    String uid,
    Exercise proposed,
    void Function() check,
  ) async {
    check();
    if (!available) throw const BackendFailure(BackendFailureKind.network);
    if (!enabled) throw const BackendFailure(BackendFailureKind.access);
    final entries = definitions.putIfAbsent(uid, () => {});
    final saved = entries.putIfAbsent(
      customExerciseKey(proposed),
      () => proposed,
    );
    if (saved.id != proposed.id) throw const CustomExerciseConflict();
    return saved;
  }
}

void main() {
  test(
    'private custom exercise identity is canonical and validates profile',
    () {
      final first = custom();
      final alternate = custom('synthetic interval');
      expect(first.id, alternate.id);
      expect(customExerciseKey(first), customExerciseKey(alternate));
      expect(
        decodeCustomExercise(
          encodeCustomExercise(first),
          customExerciseKey(first),
        ).id,
        first.id,
      );
      expect(
        () => newCustomExercise(
          'Ravni bench',
          MeasurementProfile.strength,
          MuscleGroup.chest,
        ),
        throwsFormatException,
      );
      expect(
        () => decodeCustomExercise({
          ...encodeCustomExercise(first),
          'profile': 'strength',
        }, customExerciseKey(first)),
        throwsFormatException,
      );
      expect(
        () => newCustomExercise(
          ' New ',
          MeasurementProfile.strength,
          MuscleGroup.chest,
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'local catalog persists separately and refuses conflicting definitions',
    () async {
      final store = MemoryWorkoutStore();
      final first = CustomCatalogStore(store, check: () {});
      await first.remember([custom()]);
      final recreated = CustomCatalogStore(store, check: () {});
      expect((await recreated.read()).single.id, custom().id);
      await recreated.remember([custom('synthetic interval')]);
      expect(await recreated.read(), hasLength(1));
      await expectLater(
        recreated.remember([
          newCustomExercise(
            'Synthetic interval',
            MeasurementProfile.strength,
            MuscleGroup.legs,
          ),
        ]),
        throwsA(isA<CustomExerciseConflict>()),
      );
      expect((await recreated.read()).single.id, custom().id);
      expect(
        customCatalogStorageKey('firebase', 'demo', 'A'),
        isNot(customCatalogStorageKey('firebase', 'demo', 'B')),
      );
      expect(
        customCatalogStorageKey('firebase', 'demo', 'A'),
        isNot(customCatalogStorageKey(null, null, null)),
      );
    },
  );

  test('server-confirmed new definitions restore to another device; offline input stays local', () async {
    final remote = _Remote();
    CustomCatalogService service(String uid, MemoryWorkoutStore store) =>
        CustomCatalogService(
          CustomCatalogStore(store, check: () {}),
          uid,
          remote,
          () {},
        );
    final a = service('A', MemoryWorkoutStore());
    final first = await a.add(custom());
    final restored = service('A', MemoryWorkoutStore());
    expect((await restored.load()).exercises.single.id, first.id);
    expect(
      (await service('B', MemoryWorkoutStore()).load()).exercises,
      isEmpty,
    );
    remote.available = false;
    final offline = await restored.load();
    expect(offline.exercises.single.id, first.id);
    expect(offline.canCreate, false);
    await expectLater(
      restored.add(custom('Other interval')),
      throwsA(isA<BackendFailure>()),
    );
    expect(await restored.local.read(), hasLength(1));
    remote.available = true;
    remote.enabled = false;
    expect((await restored.load()).exercises, isEmpty);
    remote.available = false;
    expect((await restored.load()).exercises, isEmpty);
  });

  test('linked analytics reconstruct only valid custom IDs from authorized history', () {
    final e = custom();
    final workout = WorkoutSession(
      id: 'a',
      startedAt: DateTime(2020),
      completedAt: DateTime(2020),
      exercises: [
        WorkoutExercise(exerciseId: e.id, exerciseName: e.name),
        WorkoutExercise(exerciseId: e.id, exerciseName: 'Different name'),
        WorkoutExercise(exerciseId: 'old-unknown', exerciseName: 'Synthetic'),
      ],
    );
    final values = customExercisesInHistory([workout]);
    expect(values, hasLength(1));
    expect(values.single.measurementProfile, MeasurementProfile.cardio);
  });
}
