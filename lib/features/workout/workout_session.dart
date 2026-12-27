// A safe shared integer bound for native Dart, JavaScript and Firestore.
const maxExactRepetitions = 9007199254740991;

bool validRepetitions(num value) =>
    value.isFinite && value >= 0 && value <= maxExactRepetitions;

/// Whole numeric values retain their legacy integer representation. Never
/// truncate a fraction or modify an invalid historical measurement.
num? canonicalRepetitions(num? value) {
  if (value is double &&
      validRepetitions(value) &&
      value == value.truncateToDouble()) {
    return value.toInt();
  }
  return value;
}

bool fractionalRepetitions(num? value) =>
    value != null && validRepetitions(value) && value != value.truncate();

enum ResistanceMode { externalWeight, bodyweight, assisted, band }

enum CarryLaterality { unilateral, bilateral }

enum CarryPosition { sides, overhead }

class WorkoutSet {
  const WorkoutSet({
    required this.id,
    this.resistanceMode,
    this.weightKg,
    this.assistanceKg,
    this.resistanceBand,
    this.repetitions,
    this.durationSeconds,
    this.distanceMeters,
    this.speedKmh,
    this.averageHeartRateBpm,
    this.energyKcal,
    this.restSeconds,
    this.cadenceRpm,
    this.jumpHeightCm,
    this.boxHeightCm,
    this.carryKettlebellCount,
    this.carryLaterality,
    this.carryPosition,
    this.notes,
  });

  final String id;
  final ResistanceMode? resistanceMode;

  /// Carry weights are the recorded total, not weight per kettlebell.
  final double? weightKg;
  final double? assistanceKg;
  final String? resistanceBand;
  final num? repetitions;
  final int? durationSeconds;
  final double? distanceMeters;
  final double? speedKmh;
  final int? averageHeartRateBpm;
  final double? energyKcal;

  // New optional fields are added only when explicitly recorded.
  final int? restSeconds;
  final double? cadenceRpm;
  final double? jumpHeightCm;
  final double? boxHeightCm;
  final int? carryKettlebellCount;
  final CarryLaterality? carryLaterality;
  final CarryPosition? carryPosition;
  final String? notes;

  bool get hasAdvancedMeasurements =>
      restSeconds != null ||
      cadenceRpm != null ||
      jumpHeightCm != null ||
      boxHeightCm != null ||
      carryKettlebellCount != null ||
      carryLaterality != null ||
      carryPosition != null ||
      notes != null;

  factory WorkoutSet.fromMap(Map<String, Object?> map) {
    final mode = map['resistanceMode'] as String?;
    return WorkoutSet(
      id: map['id'] as String,
      resistanceMode: mode == null ? null : ResistanceMode.values.byName(mode),
      weightKg: (map['weightKg'] as num?)?.toDouble(),
      assistanceKg: (map['assistanceKg'] as num?)?.toDouble(),
      resistanceBand: map['resistanceBand'] as String?,
      repetitions: canonicalRepetitions(map['repetitions'] as num?),
      durationSeconds: map['durationSeconds'] as int?,
      distanceMeters: (map['distanceMeters'] as num?)?.toDouble(),
      speedKmh: (map['speedKmh'] as num?)?.toDouble(),
      averageHeartRateBpm: map['averageHeartRateBpm'] as int?,
      energyKcal: (map['energyKcal'] as num?)?.toDouble(),
      restSeconds: map['restSeconds'] as int?,
      cadenceRpm: (map['cadenceRpm'] as num?)?.toDouble(),
      jumpHeightCm: (map['jumpHeightCm'] as num?)?.toDouble(),
      boxHeightCm: (map['boxHeightCm'] as num?)?.toDouble(),
      carryKettlebellCount: map['carryKettlebellCount'] as int?,
      carryLaterality: map['carryLaterality'] == null
          ? null
          : CarryLaterality.values.byName(map['carryLaterality'] as String),
      carryPosition: map['carryPosition'] == null
          ? null
          : CarryPosition.values.byName(map['carryPosition'] as String),
      notes: map['notes'] as String?,
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'resistanceMode': resistanceMode?.name,
    'weightKg': weightKg,
    'assistanceKg': assistanceKg,
    'resistanceBand': resistanceBand,
    'repetitions': canonicalRepetitions(repetitions),
    'durationSeconds': durationSeconds,
    'distanceMeters': distanceMeters,
    'speedKmh': speedKmh,
    'averageHeartRateBpm': averageHeartRateBpm,
    'energyKcal': energyKcal,
    if (restSeconds != null) 'restSeconds': restSeconds,
    if (cadenceRpm != null) 'cadenceRpm': cadenceRpm,
    if (jumpHeightCm != null) 'jumpHeightCm': jumpHeightCm,
    if (boxHeightCm != null) 'boxHeightCm': boxHeightCm,
    if (carryKettlebellCount != null)
      'carryKettlebellCount': carryKettlebellCount,
    if (carryLaterality != null) 'carryLaterality': carryLaterality!.name,
    if (carryPosition != null) 'carryPosition': carryPosition!.name,
    if (notes != null) 'notes': notes,
  };
}

class WorkoutExercise {
  WorkoutExercise({
    required this.exerciseId,
    required this.exerciseName,
    Iterable<WorkoutSet> sets = const [],
    this.notes,
  }) : sets = List.unmodifiable(sets);

  final String exerciseId;

  /// Saved with the session so names remain available if a custom entry is removed.
  final String exerciseName;

  final List<WorkoutSet> sets;
  final String? notes;

  factory WorkoutExercise.fromMap(Map<String, Object?> map) => WorkoutExercise(
    exerciseId: map['exerciseId'] as String,
    exerciseName: map['exerciseName'] as String,
    notes: map['notes'] as String?,
    sets: (map['sets'] as List<Object?>? ?? const []).map(
      (set) => WorkoutSet.fromMap(set as Map<String, Object?>),
    ),
  );

  Map<String, Object?> toMap() => {
    'exerciseId': exerciseId,
    'exerciseName': exerciseName,
    'notes': notes,
    'sets': sets.map((set) => set.toMap()).toList(),
  };
}

class WorkoutSession {
  WorkoutSession({
    required this.id,
    required this.startedAt,
    this.completedAt,
    Iterable<WorkoutExercise> exercises = const [],
    this.notes,
    this.editRevision = 0,
    this.originalWorkout,
  }) : exercises = List.unmodifiable(exercises);

  final String id;
  final DateTime startedAt;
  final DateTime? completedAt;
  final List<WorkoutExercise> exercises;
  final String? notes;

  /// Zero for legacy/never-edited workouts. The first completed snapshot is
  /// retained on subsequent versions, including original import provenance.
  final int editRevision;
  final WorkoutSession? originalWorkout;

  factory WorkoutSession.fromMap(Map<String, Object?> map) => WorkoutSession(
    id: map['id'] as String,
    startedAt: DateTime.fromMillisecondsSinceEpoch(
      map['startedAtMs'] as int,
      isUtc: true,
    ),
    completedAt: switch (map['completedAtMs'] as int?) {
      final int timestamp => DateTime.fromMillisecondsSinceEpoch(
        timestamp,
        isUtc: true,
      ),
      null => null,
    },
    notes: map['notes'] as String?,
    editRevision: map['editRevision'] as int? ?? 0,
    originalWorkout: map['originalWorkout'] == null
        ? null
        : WorkoutSession.fromMap(
            map['originalWorkout'] as Map<String, Object?>,
          ),
    exercises: (map['exercises'] as List<Object?>? ?? const []).map(
      (exercise) => WorkoutExercise.fromMap(exercise as Map<String, Object?>),
    ),
  );

  /// In a user's session collection, match exerciseIds with array-contains,
  /// filter isCompleted to true, and order by completedAtMs descending.
  /// The first document contains the original exercise and set order.
  Map<String, Object?> contentMap() => {
    'id': id,
    'startedAtMs': startedAt.millisecondsSinceEpoch,
    'completedAtMs': completedAt?.millisecondsSinceEpoch,
    'isCompleted': completedAt != null,
    'exerciseIds': exercises
        .map((exercise) => exercise.exerciseId)
        .toSet()
        .toList(),
    'notes': notes,
    'exercises': exercises.map((exercise) => exercise.toMap()).toList(),
  };

  Map<String, Object?> toMap() => {
    ...contentMap(),
    if (editRevision != 0) 'editRevision': editRevision,
    if (originalWorkout != null) 'originalWorkout': originalWorkout!.toMap(),
  };
}
