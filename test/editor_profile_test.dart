import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/workout/editor_profile.dart';
import 'package:gymlog/features/workout/exercise.dart';
import 'package:gymlog/features/workout/workout_draft.dart';
import 'package:gymlog/features/workout/workout_session.dart';

void main() {
  test('Duration parser accepts integer seconds and explicit min:sec only', () {
    for (final (text, expected) in [
      ('75', 75),
      ('1:15', 75),
      ('0:05', 5),
      ('0', 0),
    ]) {
      expect(parseMeasurement(SetField.duration, text), (
        value: expected,
        valid: true,
      ));
    }
    for (final text in ['1.15', '1,15', '1:60', '-2', '1:5', '1:15:00']) {
      expect(parseMeasurement(SetField.duration, text).valid, isFalse);
    }
    expect(parseMeasurement(SetField.rest, '').value, isNull);
    expect(parseMeasurement(SetField.repetitions, '4,5').value, 4.5);
  });
  test('Profiles expose only applicable fields with optional alternatives', () {
    final cardio = EditorProfile(MeasurementProfile.cardio);
    expect(cardio.sharedWeight, isFalse);
    expect(cardio.primary, SetField.duration);
    expect(cardio.fields, [
      SetField.duration,
      SetField.speed,
      SetField.distance,
      SetField.cadence,
      SetField.rest,
    ]);
    final bodyweight = EditorProfile(MeasurementProfile.bodyweight);
    expect(bodyweight.fields, contains(SetField.assistance));
    expect(bodyweight.bodyweight, isTrue);
    final conditioning = EditorProfile(MeasurementProfile.conditioning);
    expect(
      conditioning.fields,
      containsAll([SetField.repetitions, SetField.duration, SetField.weight]),
    );
    final plyo = EditorProfile(MeasurementProfile.plyometrics);
    expect(plyo.fields, [
      SetField.repetitions,
      SetField.jumpHeight,
      SetField.boxHeight,
    ]);
    expect(EditorProfile(MeasurementProfile.mobility).supportsNotes, isTrue);
  });
  test(
    'Advanced or legacy mixed entries never enter destructive compact edits',
    () {
      for (final set in [
        const WorkoutSet(id: 'legacy', weightKg: 20, durationSeconds: 30),
        const WorkoutSet(id: 'rpm', cadenceRpm: 75, durationSeconds: 30),
        const WorkoutSet(id: 'notes', notes: 'recorded'),
      ]) {
        final exercise = WorkoutExercise(
          exerciseId: 'air-bike',
          exerciseName: 'Air bike',
          sets: [set],
        );
        final draft = WorkoutDraft(
          WorkoutSession(
            id: 'draft',
            startedAt: DateTime.utc(2025),
            exercises: [exercise],
          ),
        );
        expect(
          draft.compactFor(
            exercise,
            primary: SetField.duration,
            sharedWeight: false,
          ),
          isNull,
        );
        expect(draft.canFinish, isTrue);
      }
    },
  );
  test('Raw duration slots and invalid text survive serialization', () {
    final exercise = WorkoutExercise(
      exerciseId: 'air-bike',
      exerciseName: 'Air bike',
      sets: const [
        WorkoutSet(id: 'interval', durationSeconds: 75),
        WorkoutSet(id: 'invalid'),
      ],
    );
    final draft = WorkoutDraft(
      WorkoutSession(
        id: 'draft',
        startedAt: DateTime.utc(2025),
        exercises: [exercise],
      ),
      inputs: {
        'interval': {SetField.duration.key: '1:15'},
        'invalid': {SetField.duration.key: '1:99'},
      },
      compactInputs: {
        'air-bike': CompactExerciseInput('', [
          'interval',
          null,
          'invalid',
          null,
        ], primary: SetField.duration),
      },
    );
    final restored = WorkoutDraft.fromMap(draft.toMap());
    expect(restored.canFinish, isFalse);
    final restoredExercise = restored.session.exercises.single;
    expect(
      restored
          .compactFor(
            restoredExercise,
            primary: SetField.duration,
            sharedWeight: false,
          )!
          .slots,
      ['interval', null, 'invalid', null],
    );
    expect(
      restored.textFor(restoredExercise.sets.first, SetField.duration),
      '1:15',
    );
    expect(
      restored.textFor(restoredExercise.sets.last, SetField.duration),
      '1:99',
    );
  });
}
