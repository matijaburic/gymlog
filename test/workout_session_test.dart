import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/workout/workout_session.dart';

void main() {
  test('round trips the session query fields and every ordered set', () {
    final startedAt = DateTime.utc(2025, 1, 1, 10);
    final completedAt = DateTime.utc(2025, 1, 1, 11);
    final session = WorkoutSession(
      id: 'fixture-session',
      startedAt: startedAt,
      completedAt: completedAt,
      notes: 'Workout fixture',
      exercises: [
        WorkoutExercise(
          exerciseId: 'zgibovi',
          exerciseName: 'Zgibovi',
          notes: 'Exercise fixture',
          sets: const [
            WorkoutSet(
              id: 'a',
              resistanceMode: ResistanceMode.bodyweight,
              repetitions: 4,
            ),
            WorkoutSet(
              id: 'b',
              resistanceMode: ResistanceMode.assisted,
              assistanceKg: 12.5,
              repetitions: 8,
            ),
            WorkoutSet(
              id: 'c',
              resistanceMode: ResistanceMode.band,
              resistanceBand: 'medium',
              repetitions: 10,
            ),
            WorkoutSet(
              id: 'd',
              resistanceMode: ResistanceMode.externalWeight,
              weightKg: 2.5,
              repetitions: 3,
            ),
          ],
        ),
        WorkoutExercise(
          exerciseId: 'air-bike',
          exerciseName: 'Air bike',
          sets: const [
            WorkoutSet(
              id: 'e',
              durationSeconds: 30,
              distanceMeters: 213.5,
              speedKmh: 25.62,
              averageHeartRateBpm: 120,
              energyKcal: 9.5,
            ),
          ],
        ),
        WorkoutExercise(
          exerciseId: 'zgibovi',
          exerciseName: 'Zgibovi',
          sets: const [WorkoutSet(id: 'f', repetitions: 1)],
        ),
      ],
    );

    final map = session.toMap();
    expect(map['exerciseIds'], ['zgibovi', 'air-bike']);
    expect(map['isCompleted'], isTrue);
    expect(map['completedAtMs'], completedAt.millisecondsSinceEpoch);
    final restored = WorkoutSession.fromMap(map);
    expect(restored.startedAt, startedAt);
    expect(restored.toMap(), map);
    final recordedSets = restored.exercises
        .where((entry) => entry.exerciseId == 'zgibovi')
        .expand((entry) => entry.sets);
    expect(recordedSets.map((set) => set.id), ['a', 'b', 'c', 'd', 'f']);
    expect(recordedSets.elementAt(1).assistanceKg, 12.5);
    expect(recordedSets.elementAt(3).weightKg, 2.5);
  });

  test(
    'JSON round-trip preserves partial repetitions and canonical whole values',
    () {
      for (final value in <num?>[null, 0, 4, 4.0, 4.5, 7.25, .125]) {
        final set = WorkoutSet(id: 'synthetic', repetitions: value);
        final restored = WorkoutSet.fromMap(
          jsonDecode(jsonEncode(set.toMap())) as Map<String, Object?>,
        );
        expect(restored.repetitions, value);
        if (value != null && value == value.truncate()) {
          expect(restored.toMap()['repetitions'], isA<int>());
        }
      }
    },
  );

  test(
    'drafts and missing measurements retain null while real zeros survive',
    () {
      final session = WorkoutSession(
        id: 'fixture-draft',
        startedAt: DateTime.utc(2025),
      );
      final map = session.toMap();
      expect(map['isCompleted'], isFalse);
      expect(map['completedAtMs'], isNull);
      expect(map['notes'], isNull);
      expect(WorkoutSession.fromMap(map).completedAt, isNull);

      final empty = WorkoutSet.fromMap({'id': 'fixture-empty'});
      final measurements = empty.toMap()..remove('id');
      expect(measurements.values, everyElement(isNull));
      final explicit = WorkoutSet.fromMap({
        'id': 'fixture-zero',
        'weightKg': 0,
        'repetitions': 0,
      });
      expect(explicit.toMap()['weightKg'], 0.0);
      expect(explicit.toMap()['repetitions'], 0);
      expect(explicit.toMap()['distanceMeters'], isNull);
    },
  );
}
