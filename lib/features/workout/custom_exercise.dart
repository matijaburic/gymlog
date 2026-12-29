import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'exercise.dart';
import 'exercise_catalog.dart';
import 'workout_session.dart';

const _customPrefix = 'custom-v1';
final _nameKeyPattern = RegExp(r'^[a-f0-9]{32}$');

String customExerciseNameKey(String name) {
  final normalized = normalizeExerciseName(name);
  if (name.trim() != name ||
      name.isEmpty ||
      name.length > 120 ||
      normalized.isEmpty ||
      RegExp(r'[\x00-\x1f\x7f]').hasMatch(name)) {
    throw const FormatException('Invalid custom exercise name');
  }
  return sha256.convert(utf8.encode(normalized)).toString().substring(0, 32);
}

ExerciseType _type(MeasurementProfile profile) => switch (profile) {
  MeasurementProfile.strength ||
  MeasurementProfile.bodyweight ||
  MeasurementProfile.isometric ||
  MeasurementProfile.conditioning ||
  MeasurementProfile.loadedCarry => ExerciseType.strength,
  MeasurementProfile.cardio => ExerciseType.cardio,
  MeasurementProfile.plyometrics => ExerciseType.plyometrics,
  MeasurementProfile.mobility => ExerciseType.mobility,
  MeasurementProfile.assessment => throw const FormatException(
    'Assessments are not workout exercises',
  ),
};

/// The immutable ID includes measurement metadata so an authorized shared
/// history reader can use the correct analytics without accessing private
/// catalog definitions or changing the existing workout wire schema.
Exercise newCustomExercise(
  String name,
  MeasurementProfile profile,
  MuscleGroup group,
) {
  final key = customExerciseNameKey(name);
  if (predefinedExercises.any(
    (exercise) => [exercise.name, ...exercise.aliases].any(
      (alias) => normalizeExerciseName(alias) == normalizeExerciseName(name),
    ),
  )) {
    throw const FormatException('Exercise already exists in base catalog');
  }
  return Exercise(
    id: '$_customPrefix:${profile.name}:${group.name}:$key',
    name: name,
    muscleGroup: group,
    type: _type(profile),
    isCustom: true,
    profileOverride: profile,
  );
}

String customExerciseKey(Exercise exercise) {
  final expected = newCustomExercise(
    exercise.name,
    exercise.measurementProfile,
    exercise.muscleGroup,
  );
  if (!exercise.isCustom ||
      exercise.id != expected.id ||
      exercise.type != expected.type ||
      exercise.aliases.isNotEmpty ||
      !exercise.selectable) {
    throw const FormatException('Invalid custom exercise definition');
  }
  return customExerciseNameKey(exercise.name);
}

/// Strict reconstruction from already authorized history, never a new lookup.
Exercise? customExerciseFromHistory(WorkoutExercise recorded) {
  final parts = recorded.exerciseId.split(':');
  if (parts.length != 4 ||
      parts.first != _customPrefix ||
      !_nameKeyPattern.hasMatch(parts.last)) {
    return null;
  }
  try {
    final decoded = newCustomExercise(
      recorded.exerciseName,
      MeasurementProfile.values.byName(parts[1]),
      MuscleGroup.values.byName(parts[2]),
    );
    return decoded.id == recorded.exerciseId ? decoded : null;
  } catch (_) {
    return null;
  }
}

List<Exercise> customExercisesInHistory(Iterable<WorkoutSession> history) {
  final result = <String, Exercise>{};
  for (final session in history) {
    for (final exercise in session.exercises) {
      final custom = customExerciseFromHistory(exercise);
      if (custom != null) result.putIfAbsent(custom.id, () => custom);
    }
  }
  return List.unmodifiable(result.values);
}

Map<String, Object?> encodeCustomExercise(Exercise exercise) => {
  'schemaVersion': 1,
  'id': exercise.id,
  'name': exercise.name,
  'nameKey': customExerciseKey(exercise),
  'profile': exercise.measurementProfile.name,
  'muscleGroup': exercise.muscleGroup.name,
};

Exercise decodeCustomExercise(Map<String, Object?> map, String key) {
  const fields = {
    'schemaVersion',
    'id',
    'name',
    'nameKey',
    'profile',
    'muscleGroup',
  };
  if (map.keys.toSet().difference(fields).isNotEmpty ||
      fields.difference(map.keys.toSet()).isNotEmpty ||
      map['schemaVersion'] is! int ||
      map['schemaVersion'] != 1 ||
      map['nameKey'] != key ||
      !_nameKeyPattern.hasMatch(key)) {
    throw const FormatException('Invalid custom exercise envelope');
  }
  final name = map['name'];
  final profile = map['profile'];
  final group = map['muscleGroup'];
  if (name is! String || profile is! String || group is! String) {
    throw const FormatException('Invalid custom exercise values');
  }
  final exercise = newCustomExercise(
    name,
    MeasurementProfile.values.byName(profile),
    MuscleGroup.values.byName(group),
  );
  if (exercise.id != map['id'] || customExerciseKey(exercise) != key) {
    throw const FormatException('Custom exercise identity mismatch');
  }
  return exercise;
}
