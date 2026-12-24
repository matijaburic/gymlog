import 'workout_session.dart';

enum SetField {
  weight('weightKg'),
  repetitions('repetitions');

  const SetField(this.key);
  final String key;
}

final _decimalPattern = RegExp(r'^(?:[0-9]+(?:[.,][0-9]+)?|[.,][0-9]+)$');
final _wholePattern = RegExp(r'^[0-9]+$');

({num? value, bool valid}) parseMeasurement(SetField field, String text) {
  final input = text.trim();
  if (input.isEmpty) return (value: null, valid: true);
  final value = switch (field) {
    SetField.weight when _decimalPattern.hasMatch(input) => double.tryParse(
      input.replaceAll(',', '.'),
    ),
    SetField.repetitions when _wholePattern.hasMatch(input) => int.tryParse(
      input,
    ),
    _ => null,
  };
  if (value == null ||
      !value.isFinite ||
      value < 0 ||
      (field == SetField.repetitions && value > 9007199254740991)) {
    return (value: null, valid: false);
  }
  return (value: value, valid: true);
}

String formatMeasurement(num value) {
  if (value == 0) return '0';
  final parts = value.toString().split('e');
  var decimal = parts.first;
  if (parts.length == 2) {
    final negative = decimal.startsWith('-');
    if (negative) decimal = decimal.substring(1);
    final point = decimal.indexOf('.');
    final digits = decimal.replaceAll('.', '');
    final position =
        (point < 0 ? decimal.length : point) + int.parse(parts.last);
    decimal = switch (position) {
      <= 0 => '0.${'0' * -position}$digits',
      _ when position >= digits.length =>
        '$digits${'0' * (position - digits.length)}',
      _ => '${digits.substring(0, position)}.${digits.substring(position)}',
    };
    if (negative) decimal = '-$decimal';
  }
  if (decimal.endsWith('.0')) {
    decimal = decimal.substring(0, decimal.length - 2);
  }
  return decimal.replaceAll('.', ',');
}

bool hasMeasurement(WorkoutSet set) =>
    [
      set.weightKg,
      set.assistanceKg,
      set.repetitions,
      set.durationSeconds,
      set.distanceMeters,
      set.speedKmh,
      set.averageHeartRateBpm,
      set.energyKcal,
    ].whereType<num>().any((value) => value.isFinite && value >= 0) ||
    (set.resistanceBand?.trim().isNotEmpty ?? false);

enum SetProblem { weight, repetitions, blank }

class WorkoutDraft {
  WorkoutDraft(
    this.session, [
    Map<String, Map<String, String>> inputs = const {},
  ]) : inputs = Map.unmodifiable({
         for (final entry in inputs.entries)
           entry.key: Map<String, String>.unmodifiable(entry.value),
       });

  final WorkoutSession session;

  /// Unfinished editor text is local metadata, outside the session map.
  final Map<String, Map<String, String>> inputs;

  factory WorkoutDraft.fromMap(Map<String, Object?> map) => WorkoutDraft(
    WorkoutSession.fromMap(map['session'] as Map<String, Object?>),
    (map['inputs'] as Map<String, Object?>? ?? const {}).map(
      (id, fields) => MapEntry(id, Map<String, String>.from(fields as Map)),
    ),
  );

  Map<String, Object?> toMap() => {
    'session': session.toMap(),
    'inputs': inputs,
  };

  String textFor(WorkoutSet set, SetField field) {
    final text = inputs[set.id]?[field.key];
    if (text != null) return text;
    final value = switch (field) {
      SetField.weight => set.weightKg,
      SetField.repetitions => set.repetitions,
    };
    return value == null ? '' : formatMeasurement(value);
  }

  SetProblem? problemFor(WorkoutSet set) {
    if (!parseMeasurement(
      SetField.weight,
      textFor(set, SetField.weight),
    ).valid) {
      return SetProblem.weight;
    }
    if (!parseMeasurement(
      SetField.repetitions,
      textFor(set, SetField.repetitions),
    ).valid) {
      return SetProblem.repetitions;
    }
    return hasMeasurement(set) ? null : SetProblem.blank;
  }

  bool get canFinish =>
      session.exercises.isNotEmpty &&
      session.exercises.every(
        (exercise) =>
            exercise.sets.isNotEmpty &&
            exercise.sets.every((set) => problemFor(set) == null),
      );

  WorkoutDraft withExercises(
    Iterable<WorkoutExercise> exercises, {
    Map<String, Map<String, String>>? editedInputs,
  }) {
    final ids = {
      for (final exercise in exercises)
        for (final set in exercise.sets) set.id,
    };
    return WorkoutDraft(
      WorkoutSession(
        id: session.id,
        startedAt: session.startedAt,
        notes: session.notes,
        exercises: exercises,
      ),
      {
        for (final entry in (editedInputs ?? inputs).entries)
          if (ids.contains(entry.key)) entry.key: entry.value,
      },
    );
  }
}
