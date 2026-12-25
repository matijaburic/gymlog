import '../workout/workout_session.dart';

/// One exercise result from one completed workout. A null value means that
/// measurement was not recorded, rather than a recorded zero.
class ExerciseProgressPoint {
  const ExerciseProgressPoint({
    required this.sessionId,
    required this.completedAt,
    required this.weightKg,
    required this.repetitions,
  });

  final String sessionId;
  final DateTime completedAt;
  final double? weightKg;
  final int? repetitions;

  bool get repetitionsOnly => weightKg == null && repetitions != null;
}

class ExerciseRepRecord {
  const ExerciseRepRecord({
    required this.completedAt,
    required this.repetitions,
    required this.weightKg,
  });

  final DateTime completedAt;
  final int repetitions;
  final double? weightKg;
}

class ExerciseProgress {
  ExerciseProgress._(Iterable<ExerciseProgressPoint> points, this.repRecord)
    : points = List.unmodifiable(points);

  final List<ExerciseProgressPoint> points;
  final ExerciseRepRecord? repRecord;

  ExerciseProgressPoint? get current => points.lastOrNull;
  ExerciseProgressPoint? get previous =>
      points.length < 2 ? null : points[points.length - 2];

  ExerciseProgressPoint? get weightRecord {
    ExerciseProgressPoint? result;
    for (final point in points) {
      final weight = point.weightKg;
      if (weight == null) continue;
      if (result == null ||
          weight > result.weightKg! ||
          (weight == result.weightKg &&
              _higherReps(point.repetitions, result.repetitions))) {
        result = point;
      }
    }
    return result;
  }

  double? get weightChangeKg {
    final before = previous?.weightKg;
    final after = current?.weightKg;
    if (before == null || after == null) return null;
    final change = after - before;
    return change.isFinite ? change : null;
  }

  double? get weightChangePercent {
    final before = previous?.weightKg;
    final change = weightChangeKg;
    if (before == null || before <= 0 || change == null) return null;
    final percent = change / before * 100;
    return percent.isFinite ? percent : null;
  }
}

/// Compare actual external loads only. Older compact/individual set entries
/// may have no resistance mode. A bodyweight, assisted or band value is not
/// assumed to be a comparable external load.
double? _recordedWeight(WorkoutSet set) {
  final mode = set.resistanceMode;
  if (mode != null && mode != ResistanceMode.externalWeight) return null;
  final weight = set.weightKg;
  if (weight == null || !weight.isFinite || weight < 0) return null;
  return weight;
}

int? _recordedReps(WorkoutSet set) {
  final reps = set.repetitions;
  return reps != null && reps >= 0 ? reps : null;
}

bool _higherReps(int? candidate, int? previous) =>
    candidate != null && (previous == null || candidate > previous);

/// Pure projection of the already scoped history. No database or auth access,
/// writes, estimated one-repetition maximum, or missing-to-zero conversion.
ExerciseProgress calculateExerciseProgress(
  Iterable<WorkoutSession> history,
  String exerciseId, {
  Set<String> excludedSessionIds = const {},
}) {
  final sessions =
      history
          .where(
            (session) =>
                session.completedAt != null &&
                !excludedSessionIds.contains(session.id),
          )
          .toList()
        ..sort((a, b) {
          final time = a.completedAt!.compareTo(b.completedAt!);
          return time != 0 ? time : a.id.compareTo(b.id);
        });

  final points = <ExerciseProgressPoint>[];
  ExerciseRepRecord? repRecord;
  for (final session in sessions) {
    final exercises = session.exercises.where(
      (exercise) => exercise.exerciseId == exerciseId,
    );
    if (exercises.isEmpty) continue;

    double? maxWeight;
    int? correspondingReps;
    int? maxReps;
    for (final exercise in exercises) {
      for (final set in exercise.sets) {
        final weight = _recordedWeight(set);
        final reps = _recordedReps(set);
        if (_higherReps(reps, maxReps)) maxReps = reps;
        if (reps != null &&
            (repRecord == null || reps > repRecord.repetitions)) {
          repRecord = ExerciseRepRecord(
            completedAt: session.completedAt!,
            repetitions: reps,
            weightKg: weight,
          );
        }
        if (weight != null &&
            (maxWeight == null ||
                weight > maxWeight ||
                (weight == maxWeight &&
                    _higherReps(reps, correspondingReps)))) {
          maxWeight = weight;
          correspondingReps = reps;
        }
      }
    }
    points.add(
      ExerciseProgressPoint(
        sessionId: session.id,
        completedAt: session.completedAt!,
        weightKg: maxWeight,
        repetitions: maxWeight == null ? maxReps : correspondingReps,
      ),
    );
  }
  return ExerciseProgress._(points, repRecord);
}
