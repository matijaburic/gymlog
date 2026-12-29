import '../workout/exercise.dart';
import '../workout/exercise_catalog.dart';
import '../workout/workout_draft.dart';
import '../workout/workout_session.dart';

/// The old notes convention and a decimal comma are not interchangeable.
/// The caller must choose a convention before any ambiguous value is accepted.
enum ImportCommaMode { unconfirmed, setSeparator, decimalSeparator }

enum ImportProblem {
  missingDate,
  invalidDate,
  repeatedDate,
  missingMeasurements,
  unknownExercise,
  ambiguousExercise,
  retiredExercise,
  ambiguousComma,
  unsupportedMeasurements,
  tooManySets,
}

class ImportRow {
  const ImportRow({
    required this.line,
    required this.source,
    required this.date,
    required this.name,
    required this.measurementText,
    this.exercise,
    this.sets = const [],
    this.problem,
  });

  final int line;
  final String source;
  final DateTime? date;
  final String name;
  final String measurementText;
  final Exercise? exercise;
  final List<WorkoutSet> sets;
  final ImportProblem? problem;

  bool get ready =>
      problem == null && date != null && exercise != null && sets.isNotEmpty;

  /// Use an explicit selection for aliases, variations and new exercises.
  ImportRow resolve(
    Exercise selected,
    ImportCommaMode mode, {
    String? correctedMeasurements,
  }) {
    if (date == null || problem == ImportProblem.retiredExercise) return this;
    final text = correctedMeasurements ?? measurementText;
    if (!selected.selectable ||
        selected.measurementProfile == MeasurementProfile.assessment) {
      return ImportRow(
        line: line,
        source: source,
        date: date,
        name: name,
        measurementText: text,
        exercise: selected,
        problem: ImportProblem.retiredExercise,
      );
    }
    try {
      final sets = _parseSets(text, selected.measurementProfile, mode);
      return ImportRow(
        line: line,
        source: source,
        date: date,
        name: name,
        measurementText: text,
        exercise: selected,
        sets: List.unmodifiable(sets),
      );
    } on _ParseException catch (error) {
      return ImportRow(
        line: line,
        source: source,
        date: date,
        name: name,
        measurementText: text,
        exercise: selected,
        problem: error.problem,
      );
    }
  }
}

class _ParseException implements Exception {
  const _ParseException(this.problem);

  final ImportProblem problem;
}

final _dateHr = RegExp(
  r'^([0-9]{1,2})\.\s*([0-9]{1,2})\.\s*([0-9]{4})\.?\s*:?$',
);
final _dateIso = RegExp(r'^([0-9]{4})-([0-9]{2})-([0-9]{2})\s*:?$');
final _dateLike = RegExp(r'^\d{1,4}[.-]\s*\d');
final _measurementStart = RegExp(r'\s+(?=[0-9]|[a-zA-Z]+=)');
final _number = r'[0-9]+(?:[.,][0-9]+)?';
final _weightedGroup = RegExp(
  '^($_number)\\s*(?:kg\\s*)?[x×]\\s*',
  caseSensitive: false,
);
final _nextWeight = RegExp(
  '\\s+(?=$_number\\s*(?:kg\\s*)?[x×])',
  caseSensitive: false,
);

/// Parse text without doing IO or creating workouts. Every nonempty source row
/// appears in the preview, including errors. A malformed date clears context.
List<ImportRow> parseWorkoutNotes(
  String input,
  Iterable<Exercise> catalog, {
  ImportCommaMode commaMode = ImportCommaMode.unconfirmed,
}) {
  if (input.length > 200000) {
    throw const FormatException('Import exceeds input limit');
  }
  final entries = catalog.toList(growable: false);
  final lines = input.split(RegExp(r'\r\n|\n|\r'));
  if (lines.length > 2000) {
    throw const FormatException('Import exceeds line limit');
  }
  final result = <ImportRow>[];
  final dates = <DateTime>{};
  DateTime? date;
  for (var index = 0; index < lines.length; index++) {
    final source = lines[index];
    final text = source.trim();
    if (text.isEmpty) continue;
    final hr = _dateHr.firstMatch(text);
    final iso = _dateIso.firstMatch(text);
    if (hr != null || iso != null || _dateLike.hasMatch(text)) {
      final year = int.tryParse(hr?.group(3) ?? iso?.group(1) ?? '');
      final month = int.tryParse(hr?.group(2) ?? iso?.group(2) ?? '');
      final day = int.tryParse(hr?.group(1) ?? iso?.group(3) ?? '');
      date = null;
      if (year != null &&
          year >= 1900 &&
          year <= 9999 &&
          month != null &&
          day != null) {
        final candidate = DateTime(year, month, day, 12);
        if (candidate.year == year &&
            candidate.month == month &&
            candidate.day == day) {
          date = candidate;
        }
      }
      final repeated = date != null && !dates.add(date);
      if (date == null || repeated) {
        date = null;
        result.add(
          ImportRow(
            line: index + 1,
            source: source,
            date: null,
            name: '',
            measurementText: '',
            problem: repeated
                ? ImportProblem.repeatedDate
                : ImportProblem.invalidDate,
          ),
        );
      }
      continue;
    }

    // Only exact normalized catalog names and aliases are automatically
    // resolved. If a name includes digits, consider every potential split
    // and prefer the longest exact match (e.g. exercise variations).
    final splits = _measurementStart.allMatches(text).toList().reversed;
    String? name;
    String? measurements;
    List<Exercise> matches = const [];
    for (final split in splits) {
      final candidate = text.substring(0, split.start).trim();
      final key = normalizeExerciseName(candidate);
      final found = entries
          .where(
            (exercise) => [
              exercise.name,
              ...exercise.aliases,
            ].any((alias) => normalizeExerciseName(alias) == key),
          )
          .toList();
      if (found.isNotEmpty) {
        name = candidate;
        measurements = text.substring(split.end).trim();
        matches = found;
        break;
      }
    }
    final first = _measurementStart.firstMatch(text);
    name ??= first == null ? text : text.substring(0, first.start).trim();
    measurements ??= first == null ? '' : text.substring(first.end).trim();
    // If there is no measurement text, still identify a known name.
    if (matches.isEmpty && measurements.isEmpty) {
      final key = normalizeExerciseName(name);
      matches = entries
          .where(
            (exercise) => [
              exercise.name,
              ...exercise.aliases,
            ].any((alias) => normalizeExerciseName(alias) == key),
          )
          .toList();
    }

    final row = ImportRow(
      line: index + 1,
      source: source,
      date: date,
      name: name,
      measurementText: measurements,
      problem: date == null
          ? ImportProblem.missingDate
          : matches.length > 1
          ? ImportProblem.ambiguousExercise
          : matches.isEmpty
          ? ImportProblem.unknownExercise
          : ImportProblem.missingMeasurements,
    );
    result.add(
      matches.length == 1 && date != null
          ? row.resolve(matches.single, commaMode)
          : row,
    );
  }
  return List.unmodifiable(result);
}

List<WorkoutSet> _parseSets(
  String text,
  MeasurementProfile profile,
  ImportCommaMode mode,
) {
  if (text.trim().isEmpty) {
    throw const _ParseException(ImportProblem.missingMeasurements);
  }
  final values = <WorkoutSet>[];
  void add(WorkoutSet Function(String id) create) {
    if (values.length >= 100) {
      throw const _ParseException(ImportProblem.tooManySets);
    }
    values.add(create('set-${values.length + 1}'));
  }

  num number(SetField field, String value) {
    final parsed = parseMeasurement(field, value);
    if (!parsed.valid || parsed.value == null) {
      throw const _ParseException(ImportProblem.unsupportedMeasurements);
    }
    return parsed.value!;
  }

  List<String> repetitions(String input) {
    // Whitespace around a comma unambiguously separates values. With no
    // whitespace the convention has to be chosen explicitly.
    if (mode == ImportCommaMode.unconfirmed &&
        RegExp(r'\d,\d').hasMatch(input)) {
      throw const _ParseException(ImportProblem.ambiguousComma);
    }
    final separator = mode == ImportCommaMode.setSeparator
        ? RegExp(r'\s*[;,]\s*')
        : RegExp(r'\s*;\s*|\s*,\s+|\s+,\s*');
    return input.trim().split(separator);
  }

  void strength(String input, {required bool allowUnweighted}) {
    for (final part in input.split(_nextWeight)) {
      final group = part.trim();
      final weighted = _weightedGroup.firstMatch(group);
      if ((weighted == null && !allowUnweighted) ||
          (weighted != null &&
              allowUnweighted &&
              !weighted.group(0)!.toLowerCase().contains('kg'))) {
        throw const _ParseException(ImportProblem.unsupportedMeasurements);
      }
      final weight = weighted == null
          ? null
          : number(SetField.weight, weighted.group(1)!).toDouble();
      final reps = weighted == null ? group : group.substring(weighted.end);
      for (final value in repetitions(reps)) {
        final count = number(SetField.repetitions, value.trim());
        add(
          (id) => WorkoutSet(
            id: id,
            weightKg: weight,
            repetitions: count,
            resistanceMode: weight == null
                ? null
                : ResistanceMode.externalWeight,
          ),
        );
      }
    }
  }

  int seconds(String value, String unit) {
    final normalized = unit.toLowerCase();
    if (normalized == 'min') {
      // The owner-confirmed dot notation is minutes:seconds, not decimal
      // minutes. No other dotted or comma minute notation is inferred.
      final match = RegExp(r'^([0-9]+)\.([0-5][0-9])$').firstMatch(value);
      if (match != null) {
        return number(
          SetField.duration,
          '${match.group(1)}:${match.group(2)}',
        ).toInt();
      }
      if (RegExp(r'^\d+$').hasMatch(value)) {
        final whole = int.tryParse(value);
        if (whole != null && whole <= maxExactRepetitions ~/ 60) {
          return whole * 60;
        }
      }
      throw const _ParseException(ImportProblem.unsupportedMeasurements);
    }
    return number(SetField.duration, value).toInt();
  }

  void timed(String input) {
    final pattern = RegExp(
      r'^(?:(\d+)\s*[x×]\s*)?([0-9]+(?:[.:][0-9]+)?)\s*(s|sec|sek|min)$',
      caseSensitive: false,
    );
    // Semicolons separate distinct timed sets, with explicit units per set.
    for (final part in input.split(';')) {
      final match = pattern.firstMatch(part.trim());
      if (match == null) {
        throw const _ParseException(ImportProblem.unsupportedMeasurements);
      }
      final count = match.group(1) == null ? 1 : int.tryParse(match.group(1)!);
      if (count == null || count < 1 || count > 100 - values.length) {
        throw const _ParseException(ImportProblem.tooManySets);
      }
      final duration = seconds(match.group(2)!, match.group(3)!);
      for (var i = 0; i < count; i++) {
        add((id) => WorkoutSet(id: id, durationSeconds: duration));
      }
    }
  }

  void carry(String input) {
    final pattern = RegExp(
      '^($_number)\\s*kg\\s+($_number)\\s*(m|s|sec|sek|min)\$',
      caseSensitive: false,
    );
    for (final part in input.split(';')) {
      final match = pattern.firstMatch(part.trim());
      if (match == null) {
        throw const _ParseException(ImportProblem.unsupportedMeasurements);
      }
      final weight = number(SetField.weight, match.group(1)!).toDouble();
      final unit = match.group(3)!.toLowerCase();
      final value = match.group(2)!;
      final distance = unit == 'm'
          ? number(SetField.distance, value).toDouble()
          : null;
      final duration = unit == 'm' ? null : seconds(value, unit);
      add(
        (id) => WorkoutSet(
          id: id,
          weightKg: weight,
          resistanceMode: ResistanceMode.externalWeight,
          distanceMeters: distance,
          durationSeconds: duration,
        ),
      );
    }
  }

  // Unambiguous correction grammar: one set per semicolon, named fields
  // with explicit units. Never discard unknown or duplicate metrics.
  if (text.contains('=')) {
    final allowed = switch (profile) {
      MeasurementProfile.strength => {'kg', 'reps'},
      MeasurementProfile.bodyweight => {'reps', 'assist', 'band', 'kg'},
      MeasurementProfile.cardio => {
        's',
        'm',
        'kmh',
        'rpm',
        'rest',
        'bpm',
        'kcal',
      },
      MeasurementProfile.isometric => {'s', 'kg'},
      MeasurementProfile.conditioning => {'s', 'reps', 'kg', 'rest'},
      MeasurementProfile.loadedCarry => {
        'kg',
        'm',
        's',
        'bells',
        'side',
        'position',
      },
      MeasurementProfile.plyometrics => {'reps', 'box', 'jump', 'kg'},
      MeasurementProfile.mobility => {'s'},
      MeasurementProfile.assessment => <String>{},
    };
    for (final section in text.split(';')) {
      final fields = <String, String>{};
      for (final token in section.trim().split(RegExp(r'\s+'))) {
        final parts = token.split('=');
        if (parts.length != 2 ||
            parts.last.isEmpty ||
            !allowed.contains(parts.first) ||
            fields.containsKey(parts.first)) {
          throw const _ParseException(ImportProblem.unsupportedMeasurements);
        }
        fields[parts.first] = parts.last;
      }
      num? metric(String key, SetField field) =>
          fields[key] == null ? null : number(field, fields[key]!);
      int? whole(String key) {
        final value = fields[key];
        if (value == null) return null;
        final parsed = int.tryParse(value);
        if (parsed == null || parsed < 0 || parsed > maxExactRepetitions) {
          throw const _ParseException(ImportProblem.unsupportedMeasurements);
        }
        return parsed;
      }

      double? decimal(String key) {
        final value = fields[key];
        if (value == null) return null;
        return number(SetField.weight, value).toDouble();
      }

      final weight = metric('kg', SetField.weight)?.toDouble();
      final assistance = metric('assist', SetField.assistance)?.toDouble();
      final band = fields['band'];
      if ([weight, assistance, band].where((value) => value != null).length >
          1) {
        throw const _ParseException(ImportProblem.unsupportedMeasurements);
      }
      final bells = whole('bells');
      if (bells != null && bells != 1 && bells != 2) {
        throw const _ParseException(ImportProblem.unsupportedMeasurements);
      }
      final side = fields['side'];
      final position = fields['position'];
      if ((side != null &&
              !CarryLaterality.values.any((v) => v.name == side)) ||
          (position != null &&
              !CarryPosition.values.any((v) => v.name == position))) {
        throw const _ParseException(ImportProblem.unsupportedMeasurements);
      }
      final set = WorkoutSet(
        id: 'set-${values.length + 1}',
        weightKg: weight,
        assistanceKg: assistance,
        resistanceBand: band,
        resistanceMode: weight != null
            ? ResistanceMode.externalWeight
            : assistance != null
            ? ResistanceMode.assisted
            : band != null
            ? ResistanceMode.band
            : null,
        repetitions: metric('reps', SetField.repetitions),
        durationSeconds: metric('s', SetField.duration)?.toInt(),
        distanceMeters: metric('m', SetField.distance)?.toDouble(),
        speedKmh: metric('kmh', SetField.speed)?.toDouble(),
        cadenceRpm: metric('rpm', SetField.cadence)?.toDouble(),
        restSeconds: metric('rest', SetField.rest)?.toInt(),
        averageHeartRateBpm: whole('bpm'),
        energyKcal: decimal('kcal'),
        boxHeightCm: metric('box', SetField.boxHeight)?.toDouble(),
        jumpHeightCm: metric('jump', SetField.jumpHeight)?.toDouble(),
        carryKettlebellCount: bells,
        carryLaterality: side == null
            ? null
            : CarryLaterality.values.byName(side),
        carryPosition: position == null
            ? null
            : CarryPosition.values.byName(position),
      );
      if (!hasMeasurement(set)) {
        throw const _ParseException(ImportProblem.unsupportedMeasurements);
      }
      add((_) => set);
    }
    return values;
  }

  switch (profile) {
    case MeasurementProfile.strength:
      strength(text, allowUnweighted: false);
    case MeasurementProfile.bodyweight:
    case MeasurementProfile.plyometrics:
      strength(text, allowUnweighted: true);
    case MeasurementProfile.cardio:
    case MeasurementProfile.isometric:
    case MeasurementProfile.mobility:
      timed(text);
    case MeasurementProfile.conditioning:
      if (RegExp(
        r'(?:s|sec|sek|min)\s*$',
        caseSensitive: false,
      ).hasMatch(text)) {
        timed(text);
      } else {
        strength(text, allowUnweighted: true);
      }
    case MeasurementProfile.loadedCarry:
      carry(text);
    case MeasurementProfile.assessment:
      throw const _ParseException(ImportProblem.unsupportedMeasurements);
  }
  return values;
}

/// RFC-style quoting with semicolon separators for Croatian spreadsheets.
/// Only resolved rows are exported; callers must block a commit with errors.
String workoutNotesCsv(Iterable<ImportRow> rows) {
  if (rows.any((row) => !row.ready)) {
    throw const FormatException('Unresolved import rows');
  }
  String cell(String value) {
    // Avoid spreadsheet formula injection through arbitrary exercise names.
    final escaped = RegExp(r'^\s*[=+\-@]').hasMatch(value) ? "'$value" : value;
    return '"${escaped.replaceAll('"', '""')}"';
  }

  String date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
  final buffer = StringBuffer(
    'date;exercise_id;exercise_name;set;weight_kg;resistance_mode;repetitions;duration_seconds;distance_m;speed_kmh;cadence_rpm;rest_seconds;assistance_kg;resistance_band;heart_rate_bpm;energy_kcal;box_cm;jump_cm;kettlebells;laterality;position\r\n',
  );
  final nextSet = <(String, String), int>{};
  for (final row in rows) {
    final key = (date(row.date!), row.exercise!.id);
    for (final set in row.sets) {
      final index = nextSet.update(key, (n) => n + 1, ifAbsent: () => 1);
      buffer.writeln(
        [
          date(row.date!),
          cell(row.exercise!.id),
          cell(row.exercise!.name),
          index,
          set.weightKg ?? '',
          set.resistanceMode?.name ?? '',
          set.repetitions ?? '',
          set.durationSeconds ?? '',
          set.distanceMeters ?? '',
          set.speedKmh ?? '',
          set.cadenceRpm ?? '',
          set.restSeconds ?? '',
          set.assistanceKg ?? '',
          cell(set.resistanceBand ?? ''),
          set.averageHeartRateBpm ?? '',
          set.energyKcal ?? '',
          set.boxHeightCm ?? '',
          set.jumpHeightCm ?? '',
          set.carryKettlebellCount ?? '',
          set.carryLaterality?.name ?? '',
          set.carryPosition?.name ?? '',
        ].join(';'),
      );
    }
  }
  return buffer.toString();
}
