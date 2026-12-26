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

/// Input and analytics profiles are separate from the existing exercise type
/// and muscle-group filters. Legacy/custom exercises can derive a profile
/// from their type without rewriting stored exercise IDs.
enum MeasurementProfile {
  strength,
  bodyweight,
  cardio,
  isometric,
  conditioning,
  loadedCarry,
  plyometrics,
  mobility,
  assessment,
}

class Exercise {
  const Exercise({
    required this.id,
    required this.name,
    required this.muscleGroup,
    required this.type,
    this.isCustom = false,
    this.profileOverride,
    this.aliases = const [],
    this.selectable = true,
  });

  final String id;
  final String name;
  final MuscleGroup muscleGroup;
  final ExerciseType type;
  final bool isCustom;
  final MeasurementProfile? profileOverride;
  final List<String> aliases;

  /// Hide retired assessment entries from new workout selection while
  /// retaining their stable IDs for existing drafts and historical lookup.
  final bool selectable;

  MeasurementProfile get measurementProfile =>
      profileOverride ??
      switch (type) {
        ExerciseType.strength => MeasurementProfile.strength,
        ExerciseType.cardio => MeasurementProfile.cardio,
        ExerciseType.plyometrics => MeasurementProfile.plyometrics,
        ExerciseType.mobility => MeasurementProfile.mobility,
        ExerciseType.assessment => MeasurementProfile.assessment,
      };

  factory Exercise.fromMap(Map<String, Object?> map) => Exercise(
    id: map['id'] as String,
    name: map['name'] as String,
    muscleGroup: MuscleGroup.values.byName(map['muscleGroup'] as String),
    type: ExerciseType.values.byName(map['type'] as String),
    isCustom: map['isCustom'] as bool? ?? false,
    profileOverride: switch (map['measurementProfile']) {
      final String profile => MeasurementProfile.values.byName(profile),
      _ => null,
    },
    aliases: List.unmodifiable(
      (map['aliases'] as List<Object?>? ?? const []).cast<String>(),
    ),
    selectable: map['selectable'] as bool? ?? true,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'muscleGroup': muscleGroup.name,
    'type': type.name,
    'isCustom': isCustom,
    if (profileOverride != null) 'measurementProfile': profileOverride!.name,
    if (aliases.isNotEmpty) 'aliases': aliases,
    if (!selectable) 'selectable': false,
  };
}
