import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../workout/workout_draft.dart';
import 'exercise_progress.dart';

/// Each non-null measurement is drawn at its original session index. A
/// missing measurement splits the line and never generates a zero point.
List<List<int>> progressChartSegments(
  List<double?> values, {
  List<bool>? repetitionsOnly,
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
      if (current == null) {
        current = [];
        segments.add(current);
      }
      current.add(index);
    }
  }
  return segments;
}

class ProgressChart extends StatelessWidget {
  const ProgressChart({
    super.key,
    required this.points,
    required this.repetitions,
  });

  final List<ExerciseProgressPoint> points;
  final bool repetitions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final title = repetitions ? 'Ponavljanja' : 'Najveća težina (kg)';
    final values = [
      for (final point in points)
        repetitions ? point.repetitions?.toDouble() : point.weightKg,
    ];
    final hasValues = values.any(
      (value) => value != null && value.isFinite && value >= 0,
    );
    final locale = MaterialLocalizations.of(context);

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
                    '$title, po redoslijedu treninga. '
                    'Točne vrijednosti nalaze se u rezultatima ispod.',
                child: SizedBox(
                  height: 164,
                  child: CustomPaint(
                    painter: _ProgressChartPainter(
                      values: values,
                      repetitionsOnly: repetitions
                          ? [for (final point in points) point.repetitionsOnly]
                          : null,
                      accent: repetitions ? colors.tertiary : colors.primary,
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
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      locale.formatCompactDate(
                        points.first.completedAt.toLocal(),
                      ),
                      style: theme.textTheme.bodySmall,
                      textAlign: points.length == 1
                          ? TextAlign.center
                          : TextAlign.start,
                    ),
                  ),
                  if (points.length > 1)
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
            ],
            const SizedBox(height: 8),
            Text(
              repetitions
                  ? 'Ponavljanja u seriji s najvećom težinom; bez zapisane '
                        'usporedive težine najveći zapisani broj prikazan je praznim kružićem.'
                  : 'Stvarna težina po treningu. Praznine znače da mjerenje nije zapisano.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgressChartPainter extends CustomPainter {
  const _ProgressChartPainter({
    required this.values,
    this.repetitionsOnly,
    required this.accent,
    required this.grid,
    required this.labelStyle,
  });

  final List<double?> values;
  final List<bool>? repetitionsOnly;
  final Color accent;
  final Color grid;
  final TextStyle labelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final valid = values
        .whereType<double>()
        .where((value) => value.isFinite && value >= 0)
        .toList();
    if (valid.isEmpty || size.width < 80 || size.height < 40) return;

    final low = valid.reduce(math.min);
    final high = valid.reduce(math.max);
    // Keep a useful scale for a single or constant series, without adding data.
    final padding = math.max((high - low) * .1, math.max(high * .04, 1));
    final minValue = math.max(0.0, low - padding);
    final maxValue = high + padding;
    final range = maxValue - minValue;
    if (!range.isFinite || range <= 0) return;

    final chart = Rect.fromLTRB(52, 12, size.width - 8, size.height - 12);
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var tick = 0; tick <= 2; tick++) {
      final fraction = tick / 2;
      final y = chart.bottom - chart.height * fraction;
      final value = minValue + range * fraction;
      canvas.drawLine(Offset(chart.left, y), Offset(chart.right, y), gridPaint);
      final text = TextPainter(
        text: TextSpan(
          text: formatMeasurement(double.parse(value.toStringAsFixed(1))),
          style: labelStyle,
        ),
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

    Offset position(int index) {
      final fraction = values.length == 1 ? .5 : index / (values.length - 1);
      return Offset(
        chart.left + chart.width * fraction,
        chart.bottom - chart.height * ((values[index]! - minValue) / range),
      );
    }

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
      repetitionsOnly: repetitionsOnly,
    )) {
      final path = Path();
      for (final (offset, index) in segment.indexed) {
        final point = position(index);
        if (offset == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      canvas.drawPath(path, line);
      for (final index in segment) {
        canvas.drawCircle(
          position(index),
          3.5,
          repetitionsOnly?[index] == true ? hollowDot : dot,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ProgressChartPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.repetitionsOnly != repetitionsOnly ||
      oldDelegate.accent != accent ||
      oldDelegate.grid != grid ||
      oldDelegate.labelStyle != labelStyle;
}
