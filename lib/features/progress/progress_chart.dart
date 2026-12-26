import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../workout/workout_draft.dart';
import '../workout/exercise.dart';
import 'exercise_progress.dart';
import 'progress_set_details.dart';

/// Actual elapsed time, not session index, determines horizontal placement.
/// All points (including missing measurements) define the axis. Equal time
/// stamps share the same position; a single timestamp is centered.
List<double> progressDateFractions(List<DateTime> dates) {
  if (dates.isEmpty) return const [];
  final first = dates.first.millisecondsSinceEpoch;
  final span = dates.last.millisecondsSinceEpoch - first;
  return [
    for (final date in dates)
      span == 0 ? .5 : (date.millisecondsSinceEpoch - first) / span,
  ];
}

/// Each non-null measurement is drawn at its original session date. A
/// missing measurement splits the line and never generates a zero point.
List<List<int>> progressChartSegments(
  List<double?> values, {
  List<bool>? repetitionsOnly,
  bool connect = true,
}) {
  assert(repetitionsOnly == null || repetitionsOnly.length == values.length);
  final segments = <List<int>>[];
  List<int>? current;
  for (final (index, value) in values.indexed) {
    if (value == null || !value.isFinite || value < 0) {
      current = null;
    } else {
      if (current != null &&
          repetitionsOnly != null &&
          repetitionsOnly[index] != repetitionsOnly[current.last]) {
        current = null;
      }
      if (current == null || !connect) {
        current = [];
        segments.add(current);
      }
      current.add(index);
    }
  }
  return segments;
}

class ProgressChart extends StatefulWidget {
  const ProgressChart({
    super.key,
    required this.points,
    required this.repetitions,
    this.comparable = true,
    this.metric,
    this.profile,
  });

  final List<ExerciseProgressPoint> points;
  final bool repetitions;
  final bool comparable;
  final ProgressMetric? metric;
  final MeasurementProfile? profile;

  @override
  State<ProgressChart> createState() => _ProgressChartState();
}

class _ProgressChartState extends State<ProgressChart> {
  Set<String> _selected = {};

  @override
  Widget build(BuildContext context) {
    final points = widget.points;
    final repetitions = widget.repetitions;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final metric = widget.metric;
    final title = metric != null
        ? '${metric.label} (${metric.unit})'
        : repetitions
        ? 'Ukupno ponavljanja'
        : 'Najveća težina (kg)';
    final values = [
      for (final point in points)
        metric != null
            ? point.metrics[metric]?.value
            : repetitions
            ? point.totalRepetitions
            : point.weightKg,
    ];
    final partial = [
      for (final point in points)
        metric != null
            ? point.metrics[metric]?.partial == true
            : repetitions && point.totalRepetitionsPartial,
    ];
    final hasValues = values.any(
      (value) => value != null && value.isFinite && value >= 0,
    );
    final locale = MaterialLocalizations.of(context);
    final dates = points.map((point) => point.completedAt).toList();
    final selected = [
      for (final (index, point) in points.indexed)
        if (_selected.contains(point.sessionId) && values[index] != null) point,
    ];

    return Card(
      color: colors.surfaceContainer,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 8),
            if (!hasValues)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('Nema zapisanih mjerenja.'),
              )
            else ...[
              Semantics(
                label:
                    '$title, prema datumima treninga. '
                    'Dodirni točku za sve serije ili otvori rezultate ispod.',
                child: SizedBox(
                  height: 164,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final size = constraints.biggest;
                      final positions = progressChartPositions(
                        values,
                        dates,
                        size,
                      );
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (details) {
                          final tapped = progressChartHitIndices(
                            positions,
                            details.localPosition,
                          );
                          setState(() {
                            _selected = {
                              for (final index in tapped)
                                points[index].sessionId,
                            };
                          });
                        },
                        child: CustomPaint(
                          key: ValueKey(
                            metric != null
                                ? '${metric.name}-plot'
                                : repetitions
                                ? 'total-reps-plot'
                                : 'weight-plot',
                          ),
                          painter: _ProgressChartPainter(
                            values: values,
                            dates: dates,
                            connect: metric != null
                                ? widget.comparable
                                : repetitions || widget.comparable,
                            partial: partial,
                            selectedIndices: {
                              for (final (index, point) in points.indexed)
                                if (_selected.contains(point.sessionId)) index,
                            },
                            accent: repetitions
                                ? colors.tertiary
                                : colors.primary,
                            grid: colors.outlineVariant,
                            labelStyle:
                                (theme.textTheme.bodySmall ?? const TextStyle())
                                    .copyWith(
                                      color: colors.onSurfaceVariant,
                                      fontSize: 11,
                                    ),
                          ),
                          child: const SizedBox.expand(),
                        ),
                      );
                    },
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 52, right: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        locale.formatCompactDate(
                          points.first.completedAt.toLocal(),
                        ),
                        style: theme.textTheme.bodySmall,
                        textAlign: _singleDate(points)
                            ? TextAlign.center
                            : TextAlign.start,
                      ),
                    ),
                    if (!_singleDate(points))
                      Expanded(
                        child: Text(
                          locale.formatCompactDate(
                            points.last.completedAt.toLocal(),
                          ),
                          style: theme.textTheme.bodySmall,
                          textAlign: TextAlign.end,
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              metric != null
                  ? 'Samo stvarno zapisana mjerenja. Praznine znače da nema mjerenja. Dodirni točku za sve serije.'
                  : repetitions
                  ? 'Zbroj zapisanih ponavljanja svih serija vježbe po treningu, '
                        'neovisno o otporu. Praznine znače da nema mjerenja. '
                        'Dodirni točku za sve serije.'
                  : 'Stvarna težina po treningu. Praznine znače da mjerenje nije zapisano. '
                        'Dodirni točku za sve serije.',
              style: theme.textTheme.bodySmall,
            ),
            if (partial.contains(true))
              Text(
                'Prazni kružići: djelomičan zbroj (nedostaje mjerenje u dijelu serija).',
                style: theme.textTheme.bodySmall,
              ),
            if (selected.isNotEmpty) ...[
              const Divider(),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Serije treninga',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Zatvori serije',
                    onPressed: () => setState(() => _selected = {}),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              for (final point in selected) ...[
                Text(
                  '${locale.formatFullDate(point.completedAt.toLocal())} · '
                  '${locale.formatTimeOfDay(TimeOfDay.fromDateTime(point.completedAt.toLocal()), alwaysUse24HourFormat: true)}',
                ),
                ProgressSetDetails(point: point, profile: widget.profile),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

bool _singleDate(List<ExerciseProgressPoint> points) {
  final a = points.first.completedAt.toLocal();
  final b = points.last.completedAt.toLocal();
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

/// Whole-number grid ticks with human-readable 1/2/5 × 10^n spacing.
/// Bounds enclose the padded data range; actual measurements are never rounded.
List<double> progressIntegerAxisTicks(List<double?> values) {
  final valid = values
      .whereType<double>()
      .where((value) => value.isFinite && value >= 0)
      .toList();
  if (valid.isEmpty) return const [];
  final low = valid.reduce(math.min);
  final high = valid.reduce(math.max);
  final padding = math.max((high - low) * .1, math.max(high * .04, 1));
  final lower = math.max(0.0, low - padding);
  final upper = high + padding;
  final range = upper - lower;
  if (!range.isFinite || range <= 0) return const [];
  final target = math.max(1.0, range / 3);
  final magnitude = math
      .pow(10.0, (math.log(target) / math.ln10).floor())
      .toDouble();
  final normalized = target / magnitude;
  final step =
      magnitude *
      (normalized <= 1
          ? 1
          : normalized <= 2
          ? 2
          : normalized <= 5
          ? 5
          : 10);
  if (!step.isFinite || step < 1) return const [];
  final first = (lower / step).floorToDouble() * step;
  final last = (upper / step).ceilToDouble() * step;
  final intervals = (last - first) / step;
  if (!first.isFinite ||
      !last.isFinite ||
      !intervals.isFinite ||
      intervals < 1 ||
      intervals > 6) {
    return const [];
  }
  return [
    for (var index = 0; index <= intervals.round(); index++)
      first + index * step,
  ];
}

typedef _ChartLayout = ({
  Rect rect,
  double minValue,
  double range,
  List<double> ticks,
});

_ChartLayout? _chartLayout(List<double?> values, Size size) {
  if (size.width < 80 || size.height < 40) return null;
  final ticks = progressIntegerAxisTicks(values);
  if (ticks.isEmpty) return null;
  final range = ticks.last - ticks.first;
  if (!range.isFinite || range <= 0) return null;
  return (
    rect: Rect.fromLTRB(52, 12, size.width - 8, size.height - 12),
    minValue: ticks.first,
    range: range,
    ticks: ticks,
  );
}

/// Share exact drawing coordinates with hit testing. Null measurements have
/// no marker or touch target; coincident markers expose all their workouts.
List<Offset?> progressChartPositions(
  List<double?> values,
  List<DateTime> dates,
  Size size,
) {
  final layout = _chartLayout(values, size);
  if (layout == null) return List.filled(values.length, null);
  final fractions = progressDateFractions(dates);
  final chart = layout.rect;
  return [
    for (final (index, value) in values.indexed)
      if (value != null && value.isFinite && value >= 0)
        Offset(
          chart.left + chart.width * fractions[index],
          chart.bottom -
              chart.height * ((value - layout.minValue) / layout.range),
        )
      else
        null,
  ];
}

List<int> progressChartHitIndices(List<Offset?> positions, Offset tap) {
  var nearest = 24.0;
  final indices = <int>[];
  for (final (index, position) in positions.indexed) {
    if (position == null) continue;
    final distance = (position - tap).distance;
    if (distance > 24) continue;
    if (distance < nearest - .5) {
      nearest = distance;
      indices
        ..clear()
        ..add(index);
    } else if ((distance - nearest).abs() <= .5) {
      indices.add(index);
    }
  }
  return indices;
}

class _ProgressChartPainter extends CustomPainter {
  const _ProgressChartPainter({
    required this.values,
    required this.dates,
    required this.connect,
    required this.partial,
    required this.selectedIndices,
    required this.accent,
    required this.grid,
    required this.labelStyle,
  });

  final List<double?> values;
  final List<DateTime> dates;
  final bool connect;
  final List<bool> partial;
  final Set<int> selectedIndices;
  final Color accent;
  final Color grid;
  final TextStyle labelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final layout = _chartLayout(values, size);
    if (layout == null) return;
    final chart = layout.rect;
    final minValue = layout.minValue;
    final range = layout.range;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final value in layout.ticks) {
      final fraction = (value - minValue) / range;
      final y = chart.bottom - chart.height * fraction;
      canvas.drawLine(Offset(chart.left, y), Offset(chart.right, y), gridPaint);
      final text = TextPainter(
        text: TextSpan(text: formatMeasurement(value), style: labelStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: chart.left - 5);
      text.paint(
        canvas,
        Offset(chart.left - 5 - text.width, y - text.height / 2),
      );
      text.dispose();
    }

    final positions = progressChartPositions(values, dates, size);

    final line = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final dot = Paint()..color = accent;
    final hollowDot = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final segment in progressChartSegments(
      values,
      connect: connect,
      repetitionsOnly: partial,
    )) {
      final path = Path();
      for (final (offset, index) in segment.indexed) {
        final point = positions[index]!;
        if (offset == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      canvas.drawPath(path, line);
      for (final index in segment) {
        canvas.drawCircle(
          positions[index]!,
          3.5,
          partial[index] ? hollowDot : dot,
        );
        if (selectedIndices.contains(index)) {
          canvas.drawCircle(positions[index]!, 7, hollowDot);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ProgressChartPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.dates != dates ||
      oldDelegate.connect != connect ||
      oldDelegate.partial != partial ||
      oldDelegate.selectedIndices != selectedIndices ||
      oldDelegate.accent != accent ||
      oldDelegate.grid != grid ||
      oldDelegate.labelStyle != labelStyle;
}
