import '../workout/workout_session.dart';
import '../workout/exercise.dart';

/// Planned measurements are distinct from WorkoutSession, which stores actuals.
/// WorkoutSet is reused only as the immutable measurement value object.
class WorkoutTemplate {
  WorkoutTemplate({
    required this.id,
    required String name,
    required Iterable<WorkoutExercise> exercises,
    this.archived = false,
  }) : name = name.trim(),
       exercises = List.unmodifiable(exercises) {
    if (id.isEmpty ||
        id.length > 120 ||
        this.name.isEmpty ||
        this.name.length > 120 ||
        this.exercises.isEmpty ||
        this.exercises.length > 100 ||
        this.exercises.map((e) => e.exerciseId).toSet().length !=
            this.exercises.length) {
      throw const FormatException('Invalid template');
    }
    for (final exercise in this.exercises) {
      if (exercise.exerciseId.isEmpty ||
          exercise.exerciseName.isEmpty ||
          exercise.sets.isEmpty ||
          exercise.sets.length > 100 ||
          exercise.sets.map((set) => set.id).toSet().length !=
              exercise.sets.length) {
        throw const FormatException('Invalid planned exercise');
      }
      for (final set in exercise.sets) {
        if (set.id.isEmpty ||
            set.averageHeartRateBpm != null ||
            set.energyKcal != null ||
            ![
              set.weightKg,
              set.repetitions,
              set.assistanceKg,
              set.durationSeconds,
              set.distanceMeters,
              set.speedKmh,
              set.restSeconds,
              set.cadenceRpm,
              set.jumpHeightCm,
              set.boxHeightCm,
            ].whereType<num>().every(validRepetitions)) {
          throw const FormatException('Invalid planned measurement');
        }
      }
    }
  }
  final String id;
  final String name;
  final List<WorkoutExercise> exercises;
  final bool archived;

  factory WorkoutTemplate.fromMap(Map<String, Object?> map) {
    if (map['version'] != 1) {
      throw const FormatException('Unknown template version');
    }
    return WorkoutTemplate(
      id: map['id'] as String,
      name: map['name'] as String,
      archived: map['archived'] as bool,
      exercises: (map['exercises'] as List).map(
        (e) => WorkoutExercise.fromMap(Map<String, Object?>.from(e as Map)),
      ),
    );
  }

  Map<String, Object?> toMap() => {
    'version': 1,
    'id': id,
    'name': name,
    'archived': archived,
    'exercises': exercises.map((e) => e.toMap()).toList(),
  };

  WorkoutTemplate copy({
    String? id,
    String? name,
    Iterable<WorkoutExercise>? exercises,
    bool? archived,
  }) => WorkoutTemplate(
    id: id ?? this.id,
    name: name ?? this.name,
    exercises: exercises ?? this.exercises,
    archived: archived ?? this.archived,
  );

  factory WorkoutTemplate.fromCompleted({
    required String id,
    required String name,
    required WorkoutSession session,
  }) {
    if (session.completedAt == null) {
      throw const FormatException('Not completed');
    }
    return WorkoutTemplate(
      id: id,
      name: name,
      exercises: [
        for (final exercise in session.exercises)
          WorkoutExercise(
            exerciseId: exercise.exerciseId,
            exerciseName: exercise.exerciseName,
            sets: [for (final set in exercise.sets) plannedFromRecorded(set)],
          ),
      ],
    );
  }

  bool canStartWith(Iterable<Exercise> catalog) {
    final available = catalog
        .where((exercise) => exercise.selectable)
        .map((exercise) => exercise.id)
        .toSet();
    return !archived &&
        exercises.every((exercise) => available.contains(exercise.exerciseId));
  }

  /// No target is copied into actual input. The existing compact editor owns
  /// actual set creation when the user explicitly enters a measured value.
  List<WorkoutExercise> blankActualExercises() => [
    for (final exercise in exercises)
      WorkoutExercise(
        exerciseId: exercise.exerciseId,
        exerciseName: exercise.exerciseName,
      ),
  ];
}

WorkoutSet plannedFromRecorded(WorkoutSet set) => WorkoutSet(
  id: set.id,
  weightKg: set.weightKg,
  repetitions: set.repetitions,
  durationSeconds: set.durationSeconds,
  distanceMeters: set.distanceMeters,
  restSeconds: set.restSeconds,
  assistanceKg: set.assistanceKg,
  speedKmh: set.speedKmh,
  cadenceRpm: set.cadenceRpm,
  jumpHeightCm: set.jumpHeightCm,
  boxHeightCm: set.boxHeightCm,
  resistanceMode: set.resistanceMode,
  resistanceBand: set.resistanceBand,
  carryKettlebellCount: set.carryKettlebellCount,
  carryLaterality: set.carryLaterality,
  carryPosition: set.carryPosition,
);
