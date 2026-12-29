import '../workout/workout_session.dart';
import 'workout_template.dart';

class ProgramDay {
  const ProgramDay({required this.id, required this.name, required this.plan});
  final String id;
  final String name;
  final WorkoutTemplate plan;
  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'plan': plan.toMap(),
  };
  factory ProgramDay.fromMap(Map<String, Object?> map) => ProgramDay(
    id: map['id'] as String,
    name: map['name'] as String,
    plan: WorkoutTemplate.fromMap(map['plan'] as Map<String, Object?>),
  );
}

/// The reusable program contains named ordered days with plan snapshots.
class TrainingProgram {
  TrainingProgram({
    required this.id,
    required String name,
    required Iterable<ProgramDay> days,
  }) : name = name.trim(),
       days = List.unmodifiable(days) {
    if (id.isEmpty ||
        this.name.isEmpty ||
        this.name.length > 120 ||
        this.days.isEmpty ||
        this.days.length > 100 ||
        this.days.map((d) => d.id).toSet().length != this.days.length) {
      throw const FormatException('Invalid program');
    }
    for (final day in this.days) {
      if (day.id.isEmpty ||
          day.name.trim().isEmpty ||
          day.name.length > 120 ||
          day.plan.archived) {
        throw const FormatException('Invalid program day');
      }
    }
  }
  final String id;
  final String name;
  final List<ProgramDay> days;
  Map<String, Object?> toMap() => {
    'version': 1,
    'id': id,
    'name': name,
    'days': days.map((d) => d.toMap()).toList(),
  };
  factory TrainingProgram.fromMap(Map<String, Object?> map) {
    if (map['version'] != 1) {
      throw const FormatException('Unknown program version');
    }
    return TrainingProgram(
      id: map['id'] as String,
      name: map['name'] as String,
      days: (map['days'] as List).map(
        (d) => ProgramDay.fromMap(d as Map<String, Object?>),
      ),
    );
  }
}

/// Immutable assignment stored separately from reusable programs and workouts.
/// Each day reserves a stable workout identity. History is still derived from
/// actual completed workouts; merely starting a plan is never completion.
class AssignedProgram {
  AssignedProgram({
    required this.id,
    required this.trainerUid,
    required this.clientId,
    required this.program,
    required Map<String, String> workoutIds,
  }) : workoutIds = Map.unmodifiable(workoutIds) {
    if (id.isEmpty ||
        trainerUid.isEmpty ||
        clientId.isEmpty ||
        workoutIds.length != program.days.length ||
        !program.days.every((d) => workoutIds[d.id]?.isNotEmpty ?? false) ||
        workoutIds.values.toSet().length != workoutIds.length) {
      throw const FormatException('Invalid assignment');
    }
  }
  final String id;
  final String trainerUid;
  final String clientId;
  final TrainingProgram program;
  final Map<String, String> workoutIds;
  Map<String, Object?> toMap() => {
    'version': 1,
    'id': id,
    'trainerUid': trainerUid,
    'clientId': clientId,
    'program': program.toMap(),
    'workoutIds': workoutIds,
  };
  factory AssignedProgram.fromMap(Map<String, Object?> map) {
    if (map['version'] != 1) {
      throw const FormatException('Unknown assignment version');
    }
    return AssignedProgram(
      id: map['id'] as String,
      trainerUid: map['trainerUid'] as String,
      clientId: map['clientId'] as String,
      program: TrainingProgram.fromMap(map['program'] as Map<String, Object?>),
      workoutIds: Map<String, String>.from(map['workoutIds'] as Map),
    );
  }
  WorkoutSession? actualFor(ProgramDay day, Iterable<WorkoutSession> history) =>
      history
          .where((s) => s.completedAt != null && s.id == workoutIds[day.id])
          .firstOrNull;
  int completedDays(Iterable<WorkoutSession> history) =>
      program.days.where((day) => actualFor(day, history) != null).length;
}
