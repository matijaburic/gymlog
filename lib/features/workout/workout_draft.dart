import '../programs/workout_template.dart';
import 'workout_session.dart';

enum SetField {
  weight('weightKg'),
  repetitions('repetitions'),
  duration('durationSeconds'),
  distance('distanceMeters'),
  speed('speedKmh'),
  assistance('assistanceKg'),
  rest('restSeconds'),
  cadence('cadenceRpm'),
  jumpHeight('jumpHeightCm'),
  boxHeight('boxHeightCm');

  const SetField(this.key);
  final String key;

  bool get seconds => this == duration || this == rest;
}

final _decimalPattern = RegExp(r'^(?:[0-9]+(?:[.,][0-9]+)?|[.,][0-9]+)$');
final _wholePattern = RegExp(r'^[0-9]+$');

({num? value, bool valid}) parseMeasurement(SetField field, String text) {
  final input = text.trim();
  if (input.isEmpty) return (value: null, valid: true);
  final value = switch (field) {
    SetField.duration || SetField.rest => _parseSeconds(input),
    _ when field != SetField.repetitions && _decimalPattern.hasMatch(input) =>
      double.tryParse(input.replaceAll(',', '.')),
    SetField.repetitions when _wholePattern.hasMatch(input) => int.tryParse(
      input,
    ),
    SetField.repetitions when _decimalPattern.hasMatch(input) =>
      double.tryParse(input.replaceAll(',', '.')),
    _ => null,
  };
  if (value == null ||
      !value.isFinite ||
      value < 0 ||
      (field == SetField.repetitions &&
          (!validRepetitions(value) ||
              _canonicalDecimal(input) !=
                  _canonicalDecimal(formatMeasurement(value))))) {
    return (value: null, valid: false);
  }
  return (
    value: field == SetField.repetitions ? canonicalRepetitions(value) : value,
    valid: true,
  );
}

/// Reject any entered decimal that the shared numeric representation would
/// change (including underflow or excess precision), not just malformed text.
/// Leading/trailing zeroes and the locale separator are not measurements.
int? _parseSeconds(String input) {
  if (_wholePattern.hasMatch(input)) {
    final seconds = int.tryParse(input);
    return seconds != null && seconds <= maxExactRepetitions ? seconds : null;
  }
  final parts = RegExp(r'^([0-9]+):([0-5][0-9])$').firstMatch(input);
  if (parts == null) return null;
  final minutes = int.tryParse(parts.group(1)!);
  if (minutes == null || minutes > maxExactRepetitions ~/ 60) return null;
  final seconds = minutes * 60 + int.parse(parts.group(2)!);
  return seconds <= maxExactRepetitions ? seconds : null;
}

String _canonicalDecimal(String input) {
  final parts = input.replaceAll(',', '.').split('.');
  final whole = parts.first.replaceFirst(RegExp(r'^0+'), '');
  final fraction = parts.length == 2
      ? parts.last.replaceFirst(RegExp(r'0+$'), '')
      : '';
  return '${whole.isEmpty ? '0' : whole}${fraction.isEmpty ? '' : '.$fraction'}';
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
      set.restSeconds,
      set.cadenceRpm,
      set.jumpHeightCm,
      set.boxHeightCm,
    ].whereType<num>().any((value) => value.isFinite && value >= 0) ||
    (set.resistanceBand?.trim().isNotEmpty ?? false) ||
    (set.notes?.trim().isNotEmpty ?? false);

enum SetProblem { weight, repetitions, measurement, blank }

class CompactExerciseInput {
  CompactExerciseInput(
    this.weight,
    Iterable<String?> slots, {
    this.primary = SetField.repetitions,
  }) : slots = List.unmodifiable(slots);

  static const slotCount = 4;

  final String weight;
  final SetField primary;
  final List<String?> slots;

  factory CompactExerciseInput.fromMap(Map<String, Object?> map) {
    final slots = (map['slots'] as List).cast<String?>();
    if (slots.length != slotCount) {
      throw const FormatException('Invalid compact workout slots');
    }
    return CompactExerciseInput(
      map['weight'] as String,
      slots,
      primary: map['primary'] == null
          ? SetField.repetitions
          : SetField.values.byName(map['primary'] as String),
    );
  }

  Map<String, Object?> toMap() => {
    'weight': weight,
    'slots': slots,
    if (primary != SetField.repetitions) 'primary': primary.name,
  };
}

class WorkoutDraft {
  WorkoutDraft(
    this.session, {
    Map<String, Map<String, String>> inputs = const {},
    Map<String, CompactExerciseInput> compactInputs = const {},
    this.plannedTemplate,
    Iterable<String> completedSetIds = const [],
  }) : compactInputs = Map.unmodifiable(compactInputs),
       inputs = Map.unmodifiable({
         for (final entry in inputs.entries)
           entry.key: Map<String, String>.unmodifiable(entry.value),
       }) {
    final requested = completedSetIds.toSet();
    _completedSetIds = Set.unmodifiable({
      for (final exercise in session.exercises)
        for (final set in exercise.sets)
          if (requested.contains(set.id) && problemFor(set) == null) set.id,
    });
  }

  final WorkoutSession session;

  /// Immutable local plan snapshot; never serialized in completed history.
  final WorkoutTemplate? plannedTemplate;

  /// Unfinished editor text is local metadata, outside the session map.
  final Map<String, Map<String, String>> inputs;

  /// Slot positions and shared input that may not yet belong to any set.
  final Map<String, CompactExerciseInput> compactInputs;

  /// Local-only progress marks, never part of a completed session or plan.
  /// Stable IDs prevent a mark from moving to another set after removal.
  late final Set<String> _completedSetIds;
  Set<String> get completedSetIds => _completedSetIds;

  bool isSetCompleted(WorkoutSet set) => completedSetIds.contains(set.id);

  WorkoutDraft withCompletedSetIds(Iterable<String> ids) => WorkoutDraft(
    session,
    plannedTemplate: plannedTemplate,
    inputs: inputs,
    compactInputs: compactInputs,
    completedSetIds: ids,
  );

  factory WorkoutDraft.fromMap(Map<String, Object?> map) => WorkoutDraft(
    WorkoutSession.fromMap(map['session'] as Map<String, Object?>),
    plannedTemplate: map['plannedTemplate'] == null
        ? null
        : WorkoutTemplate.fromMap(
            map['plannedTemplate'] as Map<String, Object?>,
          ),
    inputs: (map['inputs'] as Map<String, Object?>? ?? const {}).map(
      (id, fields) => MapEntry(id, Map<String, String>.from(fields as Map)),
    ),
    completedSetIds: map['completedSetIds'] is List
        ? (map['completedSetIds'] as List).whereType<String>()
        : const [],
    compactInputs: (map['compactInputs'] as Map<String, Object?>? ?? const {})
        .map(
          (id, input) => MapEntry(
            id,
            CompactExerciseInput.fromMap(input as Map<String, Object?>),
          ),
        ),
  );

  Map<String, Object?> toMap() => {
    'session': session.toMap(),
    if (plannedTemplate != null) 'plannedTemplate': plannedTemplate!.toMap(),
    'inputs': inputs,
    if (completedSetIds.isNotEmpty)
      'completedSetIds': completedSetIds.toList()..sort(),
    if (compactInputs.isNotEmpty)
      'compactInputs': compactInputs.map(
        (id, input) => MapEntry(id, input.toMap()),
      ),
  };

  String textFor(WorkoutSet set, SetField field) {
    final text = inputs[set.id]?[field.key];
    if (text != null) return text;
    final value = switch (field) {
      SetField.weight => set.weightKg,
      SetField.repetitions => set.repetitions,
      SetField.duration => set.durationSeconds,
      SetField.distance => set.distanceMeters,
      SetField.speed => set.speedKmh,
      SetField.assistance => set.assistanceKg,
      SetField.rest => set.restSeconds,
      SetField.cadence => set.cadenceRpm,
      SetField.jumpHeight => set.jumpHeightCm,
      SetField.boxHeight => set.boxHeightCm,
    };
    return value == null ? '' : formatMeasurement(value);
  }

  CompactExerciseInput? compactFor(
    WorkoutExercise exercise, {
    SetField primary = SetField.repetitions,
    bool sharedWeight = true,
  }) {
    final sets = exercise.sets;
    if (sets.length > CompactExerciseInput.slotCount) return null;
    final saved = compactInputs[exercise.exerciseId];
    final ids = sets.map((set) => set.id).toList();
    if (saved != null &&
        saved.primary != primary &&
        sets.isEmpty &&
        saved.weight.isNotEmpty) {
      return null;
    }
    final savedOrder = saved?.primary == primary
        ? saved?.slots.whereType<String>().toList()
        : null;
    final useSavedSlots =
        savedOrder != null &&
        savedOrder.length == ids.length &&
        ids.indexed.every((entry) => savedOrder[entry.$1] == entry.$2);
    final weight = sets.isNotEmpty
        ? textFor(sets.first, SetField.weight)
        : useSavedSlots
        ? saved!.weight
        : '';
    if (!sharedWeight &&
        (weight.isNotEmpty || (saved?.weight.isNotEmpty ?? false))) {
      return null;
    }
    for (final set in sets) {
      if ((sharedWeight && textFor(set, SetField.weight) != weight) ||
          textFor(set, primary).trim().isEmpty ||
          (inputs[set.id]?.entries.any(
                (entry) =>
                    entry.key != primary.key &&
                    (entry.key != SetField.weight.key || !sharedWeight) &&
                    entry.value.isNotEmpty,
              ) ??
              false) ||
          set.toMap().entries.any(
            (entry) =>
                entry.key != 'id' &&
                (entry.key != SetField.weight.key || !sharedWeight) &&
                entry.key != primary.key &&
                entry.value != null,
          )) {
        return null;
      }
    }
    return CompactExerciseInput(
      weight,
      useSavedSlots
          ? saved!.slots
          : [
              ...ids,
              ...List<String?>.filled(
                CompactExerciseInput.slotCount - ids.length,
                null,
              ),
            ],
      primary: primary,
    );
  }

  /// A primary-only compact view of advanced records. Editing an existing
  /// slot must preserve its other measurements, not replace the set map.
  CompactExerciseInput? retainedPrimarySlots(
    WorkoutExercise exercise,
    SetField primary,
  ) {
    final ids = exercise.sets.map((set) => set.id).toList();
    if (ids.isEmpty || ids.length > CompactExerciseInput.slotCount) return null;
    final saved = compactInputs[exercise.exerciseId];
    final order = saved?.primary == primary
        ? saved?.slots.whereType<String>().toList()
        : null;
    final useSaved =
        order != null &&
        order.length == ids.length &&
        ids.indexed.every((entry) => order[entry.$1] == entry.$2);
    return CompactExerciseInput(
      saved?.weight ?? '',
      useSaved
          ? saved!.slots
          : [
              ...ids,
              ...List<String?>.filled(
                CompactExerciseInput.slotCount - ids.length,
                null,
              ),
            ],
      primary: primary,
    );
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
    for (final field in SetField.values) {
      if (!parseMeasurement(field, textFor(set, field)).valid) {
        return SetProblem.measurement;
      }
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
    List<WorkoutExercise> exercises, {
    Map<String, Map<String, String>>? editedInputs,
    Map<String, CompactExerciseInput>? editedCompactInputs,
  }) {
    final exerciseIds = exercises
        .map((exercise) => exercise.exerciseId)
        .toSet();
    final ids = {
      for (final exercise in exercises)
        for (final set in exercise.sets) set.id,
    };
    return WorkoutDraft(
      WorkoutSession(
        id: session.id,
        startedAt: session.startedAt,
        linkedAuthor: session.linkedAuthor,
        notes: session.notes,
        exercises: exercises,
      ),
      plannedTemplate: plannedTemplate,
      completedSetIds: completedSetIds,
      inputs: {
        for (final entry in (editedInputs ?? inputs).entries)
          if (ids.contains(entry.key)) entry.key: entry.value,
      },
      compactInputs: {
        for (final entry in (editedCompactInputs ?? compactInputs).entries)
          if (exerciseIds.contains(entry.key)) entry.key: entry.value,
      },
    );
  }
}
