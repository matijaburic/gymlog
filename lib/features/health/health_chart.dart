import 'package:material_ui/material_ui.dart';

import '../progress/progress_chart.dart';
import '../workout/workout_draft.dart';
import 'health_metrics.dart';
import 'health_record.dart';

class HealthMetricCard extends StatelessWidget {
  const HealthMetricCard({
    super.key,
    required this.metric,
    required this.records,
  });
  final HealthMetric metric;
  final List<HealthRecord> records;

  @override
  Widget build(BuildContext context) {
    final dates = records.reversed.map((r) => r.localDate).toList();
    final values = records.reversed
        .map((r) => metric.reading(r)?.toDouble())
        .toList();
    final current = records.isEmpty ? null : metric.reading(records.first);
    final previous = records.length < 2 ? null : metric.reading(records[1]);
    final change = healthChange(metric, records);
    final theme = Theme.of(context);
    final local = MaterialLocalizations.of(context);
    String display(num? value) =>
        value == null ? '—' : healthValue(value, metric.unit);
    final hasValues = values.any((v) => v != null);
    return Card(
      color: theme.colorScheme.surfaceContainer,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(metric.title, style: theme.textTheme.titleMedium),
            Text('Zadnje mjerenje: ${display(current)}'),
            Text('Prethodno: ${display(previous)}'),
            Text(
              'Promjena: ${change == null ? '—' : '${change > 0 ? '+' : ''}${display(change)}'}',
            ),
            if (records.length > 1 && records[0].date == records[1].date)
              const Text('Redoslijed mjerenja na isti datum nije potvrđen.'),
            if (!metric.comparable)
              const Text(
                'Skala ili način mjerenja nije potvrđen; bez usporedbe.',
              ),
            if (!hasValues)
              const Text('Nema zapisanih mjerenja.')
            else ...[
              SizedBox(
                height: 150,
                child: CustomPaint(
                  painter: _HealthPainter(
                    values,
                    dates,
                    theme.colorScheme.primary,
                    theme.colorScheme.outlineVariant,
                    theme.colorScheme.onSurfaceVariant,
                    metric.comparable,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
              Row(
                children: [
                  Expanded(child: Text(local.formatCompactDate(dates.first))),
                  if (dates.length > 1)
                    Text(local.formatCompactDate(dates.last)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HealthPainter extends CustomPainter {
  const _HealthPainter(
    this.values,
    this.dates,
    this.accent,
    this.grid,
    this.label,
    this.connect,
  );
  final List<double?> values;
  final List<DateTime> dates;
  final Color accent, grid, label;
  final bool connect;

  @override
  void paint(Canvas canvas, Size size) {
    final ticks = progressIntegerAxisTicks(values);
    if (ticks.isEmpty || size.width < 80 || size.height < 40) return;
    final rect = Rect.fromLTRB(52, 12, size.width - 8, size.height - 12);
    final range = ticks.last - ticks.first;
    for (final tick in ticks) {
      final y = rect.bottom - rect.height * (tick - ticks.first) / range;
      canvas.drawLine(
        Offset(rect.left, y),
        Offset(rect.right, y),
        Paint()
          ..color = grid
          ..strokeWidth = 1,
      );
      final text = TextPainter(
        text: TextSpan(
          text: formatMeasurement(tick),
          style: TextStyle(color: label, fontSize: 11),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: rect.left - 5);
      text.paint(
        canvas,
        Offset(rect.left - 5 - text.width, y - text.height / 2),
      );
      text.dispose();
    }
    final positions = progressChartPositions(values, dates, size);
    for (final segment in progressChartSegments(values, connect: connect)) {
      final path = Path();
      for (final (index, pointIndex) in segment.indexed) {
        final p = positions[pointIndex]!;
        if (index == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
      for (final pointIndex in segment) {
        canvas.drawCircle(positions[pointIndex]!, 3.5, Paint()..color = accent);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HealthPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.dates != dates ||
      oldDelegate.accent != accent ||
      oldDelegate.grid != grid ||
      oldDelegate.label != label ||
      oldDelegate.connect != connect;
}
