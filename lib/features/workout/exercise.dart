enum MuscleGroup {
  chest('Prsa'),
  back('Leđa'),
  shoulders('Ramena'),
  arms('Ruke'),
  legs('Noge'),
  core('Trup'),
  fullBody('Cijelo tijelo');

  const MuscleGroup(this.label);

  final String label;
}

enum ExerciseType {
  strength('Snaga'),
  cardio('Kardio'),
  plyometrics('Pliometrija'),
  mobility('Mobilnost i disanje'),
  assessment('Testiranje');

  const ExerciseType(this.label);

  final String label;
}

class Exercise {
  const Exercise({
    required this.id,
    required this.name,
    required this.muscleGroup,
    required this.type,
    this.isCustom = false,
  });

  final String id;
  final String name;
  final MuscleGroup muscleGroup;
  final ExerciseType type;
  final bool isCustom;

  factory Exercise.fromMap(Map<String, Object?> map) => Exercise(
    id: map['id'] as String,
    name: map['name'] as String,
    muscleGroup: MuscleGroup.values.byName(map['muscleGroup'] as String),
    type: ExerciseType.values.byName(map['type'] as String),
    isCustom: map['isCustom'] as bool? ?? false,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'muscleGroup': muscleGroup.name,
    'type': type.name,
    'isCustom': isCustom,
  };
}
