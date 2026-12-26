import 'exercise.dart';
import 'workout_draft.dart';

/// The compact row optimizes the usual entry; expand for individual
/// measurements or alternate modalities without discarding existing values.
class EditorProfile {
  const EditorProfile(this.profile);
  final MeasurementProfile profile;

  SetField get primary => switch (profile) {
    MeasurementProfile.cardio ||
    MeasurementProfile.isometric ||
    MeasurementProfile.loadedCarry ||
    MeasurementProfile.mobility ||
    MeasurementProfile.assessment => SetField.duration,
    _ => SetField.repetitions,
  };

  bool get sharedWeight => switch (profile) {
    MeasurementProfile.strength ||
    MeasurementProfile.isometric ||
    MeasurementProfile.conditioning ||
    MeasurementProfile.loadedCarry => true,
    _ => false,
  };

  List<SetField> get fields => switch (profile) {
    MeasurementProfile.strength => [SetField.weight, SetField.repetitions],
    MeasurementProfile.bodyweight => [
      SetField.repetitions,
      SetField.assistance,
      SetField.weight,
    ],
    MeasurementProfile.cardio || MeasurementProfile.assessment => [
      SetField.duration,
      SetField.speed,
      SetField.distance,
      SetField.cadence,
      SetField.rest,
    ],
    MeasurementProfile.isometric => [SetField.duration, SetField.weight],
    MeasurementProfile.conditioning => [
      SetField.weight,
      SetField.repetitions,
      SetField.duration,
      SetField.rest,
    ],
    MeasurementProfile.loadedCarry => [
      SetField.weight,
      SetField.distance,
      SetField.duration,
    ],
    MeasurementProfile.plyometrics => [
      SetField.repetitions,
      SetField.jumpHeight,
      SetField.boxHeight,
    ],
    MeasurementProfile.mobility => [SetField.duration],
  };

  bool get carry => profile == MeasurementProfile.loadedCarry;
  bool get bodyweight => profile == MeasurementProfile.bodyweight;
  bool get supportsNotes => profile == MeasurementProfile.mobility;
}
