import '../workout/workout_draft.dart';
import '../workout/workout_session.dart';

/// Exact recorded resistance configuration. Missing/ambiguous configurations
/// stay descriptive only: they cannot establish a personal record.
typedef ProgressVariant = ({
  ResistanceMode? mode,
  double? assistanceKg,
  String? band,
  double? recordedWeight,
  bool comparable,
});

const ProgressVariant externalProgressVariant = (
  mode: ResistanceMode.externalWeight,
  assistanceKg: null,
  band: null,
  recordedWeight: null,
  comparable: true,
);

ProgressVariant _variantFor(WorkoutSet set) {
  final mode = set.resistanceMode;
  final weight = set.weightKg;
  final assistance = set.assistanceKg;
  final band = set.resistanceBand;
  final hasBand = band != null && band.trim().isNotEmpty;
  bool valid(double? value) => value != null && value.isFinite && value >= 0;
  if ((mode == ResistanceMode.externalWeight ||
          (mode == null && valid(weight))) &&
      assistance == null &&
      !hasBand) {
    return externalProgressVariant;
  }
  // The model has no equipment IDs or band tension units. Do not infer the
  // meaning of mixed resistance metadata, or equate unknown assistance levels.
  final comparable = switch (mode) {
    ResistanceMode.bodyweight =>
      weight == null && assistance == null && !hasBand,
    ResistanceMode.assisted => valid(assistance) && weight == null && !hasBand,
    ResistanceMode.band => hasBand && weight == null && assistance == null,
    _ => false,
  };
  return (
    mode: mode,
    assistanceKg: valid(assistance) ? assistance : null,
    band: hasBand ? band : null,
    recordedWeight: valid(weight) ? weight : null,
    comparable: comparable,
  );
}

/// Actual metrics, with explicit units and partial-total metadata.
enum ProgressMetric {
  totalReps('Ukupno ponavljanja', 'pon.'),
  activeDuration('Ukupno aktivno trajanje', 's'),
  longestSet('Najdulja serija', 's'),
  maxSpeed('Najveća zapisana brzina', 'km/h'),
  totalDistance('Ukupna udaljenost', 'm'),
  maxCadence('Najveća zapisana kadenca', 'RPM'),
  maxLoad('Najveće opterećenje', 'kg'),
  carryWeight('Najveća ukupna nošena težina', 'kg'),
  jumpHeight('Najveća visina skoka', 'cm'),
  boxHeight('Najveća visina kutije', 'cm');

  const ProgressMetric(this.label, this.unit);
  final String label;
  final String unit;
}

class MetricReading {
  const MetricReading(this.label, {this.partial = false});
  final String label;
  final bool partial;
  double? get value => double.tryParse(label.replaceAll(',', '.'));
  String get display => partial ? '$label (djelomično)' : label;
  String withUnit(String unit) =>
      '$label $unit${partial ? ' (djelomično)' : ''}';
}

/// One exercise result from one completed workout. A null value means that
/// measurement was not recorded, rather than a recorded zero.
class ExerciseProgressPoint {
  const ExerciseProgressPoint({
    required this.sessionId,
    required this.completedAt,
    required this.weightKg,
    required this.repetitions,
    this.hasVariant = true,
    this.uncomparedRepetitions = const [],
    this.sets = const [],
    this.totalRepetitionsLabel,
    this.totalRepetitionsPartial = false,
    this.metrics = const {},
  });

  final String sessionId;
  final DateTime completedAt;
  final double? weightKg;
  final num? repetitions;
  final bool hasVariant;
  final List<num?> uncomparedRepetitions;

  /// All sets of this exercise in their original order, independent of the
  /// resistance selection. This is a read-only projection of scoped history.
  final List<WorkoutSet> sets;

  /// Exact decimal sum of recorded repetitions across the entire workout.
  /// Null means no repetitions were recorded. The chart uses a double only
  /// for coordinates, not for the displayed total.
  final String? totalRepetitionsLabel;
  final bool totalRepetitionsPartial;
  final Map<ProgressMetric, MetricReading> metrics;
  String get totalRepetitionsDisplay => totalRepetitionsLabel == null
      ? '—'
      : '${totalRepetitionsLabel!}${totalRepetitionsPartial ? ' (djelomično)' : ''}';

  double? get totalRepetitions => totalRepetitionsLabel == null
      ? null
      : double.tryParse(totalRepetitionsLabel!.replaceAll(',', '.'));

  bool get repetitionsOnly => weightKg == null && repetitions != null;
}

class ExerciseRepRecord {
  const ExerciseRepRecord({
    required this.completedAt,
    required this.repetitions,
    required this.weightKg,
  });

  final DateTime completedAt;
  final num repetitions;
  final double? weightKg;
}

class ExerciseProgress {
  ExerciseProgress._(
    Iterable<ExerciseProgressPoint> points,
    this.repRecord,
    this.variant,
    Iterable<ProgressVariant> variants,
  ) : points = List.unmodifiable(points),
      variants = List.unmodifiable(variants);

  final ProgressVariant variant;
  final List<ProgressVariant> variants;

  final List<ExerciseProgressPoint> points;
  final ExerciseRepRecord? repRecord;

  ExerciseProgressPoint? get current => points.lastOrNull;
  ExerciseProgressPoint? get previous =>
      points.length < 2 ? null : points[points.length - 2];

  ExerciseProgressPoint? get weightRecord {
    if (!variant.comparable) return null;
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
    if (!variant.comparable) return null;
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

num? _recordedReps(WorkoutSet set) {
  final reps = set.repetitions;
  return reps != null && validRepetitions(reps) ? reps : null;
}

/// Sum the accepted decimal representations rather than accumulating binary
/// floating-point errors (for example 0.1 + 0.2 must display as 0.3).
String? exactRecordedSum(Iterable<num?> values) {
  BigInt? sum;
  var scale = 0;
  for (final reps in values) {
    if (reps == null) continue;
    final parts = formatMeasurement(reps).split(',');
    final decimals = parts.length == 2 ? parts.last.length : 0;
    final digits = BigInt.parse(parts.join());
    if (sum == null) {
      sum = digits;
      scale = decimals;
    } else if (decimals > scale) {
      sum = sum * BigInt.from(10).pow(decimals - scale) + digits;
      scale = decimals;
    } else {
      sum += digits * BigInt.from(10).pow(scale - decimals);
    }
  }
  if (sum == null) return null;
  final digits = sum.toString().padLeft(scale + 1, '0');
  if (scale == 0) return digits;
  final end = digits.length - scale;
  final fraction = digits.substring(end).replaceFirst(RegExp(r'0+$'), '');
  return fraction.isEmpty
      ? digits.substring(0, end)
      : '${digits.substring(0, end)},$fraction';
}

bool _higherReps(num? candidate, num? previous) =>
    candidate != null && (previous == null || candidate > previous);

/// Pure projection of the already scoped history. No database or auth access,
/// writes, estimated one-repetition maximum, or missing-to-zero conversion.
ExerciseProgress calculateExerciseProgress(
  Iterable<WorkoutSession> history,
  String exerciseId, {
  Set<String> excludedSessionIds = const {},
  ProgressVariant? selectedVariant,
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

  final exerciseSessions = [
    for (final session in sessions)
      if (session.exercises.any((entry) => entry.exerciseId == exerciseId))
        (
          session: session,
          sets: [
            for (final entry in session.exercises)
              if (entry.exerciseId == exerciseId) ...entry.sets,
          ],
        ),
  ];
  final variants = <ProgressVariant>{
    for (final entry in exerciseSessions.reversed)
      for (final set in entry.sets) _variantFor(set),
  };
  final variant = variants.contains(selectedVariant)
      ? selectedVariant!
      : variants.contains(externalProgressVariant)
      ? externalProgressVariant
      : variants.where((value) => value.comparable).firstOrNull ??
            variants.firstOrNull ??
            externalProgressVariant;

  final points = <ExerciseProgressPoint>[];
  ExerciseRepRecord? repRecord;
  for (final entry in exerciseSessions) {
    final session = entry.session;
    final sets = entry.sets
        .where((set) => _variantFor(set) == variant)
        .toList();
    double? maxWeight;
    num? correspondingReps;
    num? maxReps;
    var recordedRepSets = 0;
    for (final set in sets) {
      final weight = variant == externalProgressVariant
          ? _recordedWeight(set)
          : null;
      final reps = _recordedReps(set);
      if (reps != null) recordedRepSets++;
      if (_higherReps(reps, maxReps)) maxReps = reps;
      if (variant.comparable &&
          reps != null &&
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
              (weight == maxWeight && _higherReps(reps, correspondingReps)))) {
        maxWeight = weight;
        correspondingReps = reps;
      }
    }
    // With an unknown assistance/band/combined resistance, even two sets
    // within a single session need not be comparable. Never select a maximum.
    final reps = maxWeight != null
        ? correspondingReps
        : variant.comparable || recordedRepSets == 1
        ? maxReps
        : null;
    points.add(
      ExerciseProgressPoint(
        sessionId: session.id,
        completedAt: session.completedAt!,
        weightKg: maxWeight,
        repetitions: reps,
        hasVariant: sets.isNotEmpty,
        sets: List.unmodifiable(entry.sets),
        totalRepetitionsLabel: exactRecordedSum(entry.sets.map(_recordedReps)),
        totalRepetitionsPartial:
            entry.sets.any((set) => _recordedReps(set) != null) &&
            entry.sets.any((set) => _recordedReps(set) == null),
        uncomparedRepetitions: variant.comparable
            ? const []
            : List.unmodifiable(sets.map(_recordedReps)),
      ),
    );
  }
  return ExerciseProgress._(points, repRecord, variant, variants);
}
