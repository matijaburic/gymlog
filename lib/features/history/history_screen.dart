import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/destination.dart';
import '../../shared/empty_panel.dart';
import '../workout/workout_controller.dart';
import '../workout/workout_draft.dart';
import '../workout/workout_session.dart';

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(workoutHistoryProvider)
      .when(
        loading: () => const Center(
          child: CircularProgressIndicator(
            semanticsLabel: 'Učitavanje povijesti treninga',
          ),
        ),
        error: (_, _) => Column(
          children: [
            const EmptyPanel(
              icon: Icons.error_outline,
              title: 'Povijest treninga nije dostupna',
              message: 'Provjeri pohranu i pokušaj ponovno.',
            ),
            TextButton(
              onPressed: () => ref.invalidate(workoutHistoryProvider),
              child: const Text('Pokušaj ponovno'),
            ),
          ],
        ),
        data: (sessions) => sessions.isEmpty
            ? const EmptyPanel(
                icon: Destination.history.icon,
                title: 'Još nema treninga',
                message: 'Ovdje ćeš moći pregledati sve završene treninge.',
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final session in sessions)
                    _SessionCard(key: ValueKey(session.id), session: session),
                ],
              ),
      );
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({super.key, required this.session});

  final WorkoutSession session;

  @override
  Widget build(BuildContext context) {
    final completed = session.completedAt!.toLocal();
    final locale = MaterialLocalizations.of(context);
    final time = locale.formatTimeOfDay(
      TimeOfDay.fromDateTime(completed),
      alwaysUse24HourFormat: true,
    );
    return Card(
      color: Theme.of(context).colorScheme.surfaceContainer,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        title: Text(locale.formatFullDate(completed)),
        subtitle: Text(time),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (session.notes case final notes? when notes.isNotEmpty)
            Text(notes),
          for (final exercise in session.exercises) ...[
            const Divider(),
            Semantics(
              header: true,
              child: Text(
                exercise.exerciseName,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (exercise.notes case final notes? when notes.isNotEmpty)
              Text(notes),
            if (exercise.sets.isEmpty) const Text('Nema zapisanih serija.'),
            for (final (index, set) in exercise.sets.indexed)
              _SetDetails(index, set),
          ],
        ],
      ),
    );
  }
}

class _SetDetails extends StatelessWidget {
  const _SetDetails(this.index, this.set);

  final int index;
  final WorkoutSet set;

  @override
  Widget build(BuildContext context) {
    final details = <String>[
      _measure('Težina', set.weightKg, ' kg'),
      _measure('Ponavljanja', set.repetitions),
      if (set.resistanceMode case final mode?)
        switch (mode) {
          ResistanceMode.externalWeight => 'Vanjsko opterećenje',
          ResistanceMode.bodyweight => 'Vlastita težina',
          ResistanceMode.assisted => 'Potpomognuto',
          ResistanceMode.band => 'Elastična traka',
        },
      if (set.assistanceKg != null) _measure('Pomoć', set.assistanceKg, ' kg'),
      if (set.resistanceBand case final band? when band.isNotEmpty)
        'Traka: $band',
      if (set.durationSeconds != null)
        _measure('Trajanje', set.durationSeconds, ' s'),
      if (set.distanceMeters != null)
        _measure('Udaljenost', set.distanceMeters, ' m'),
      if (set.speedKmh != null) _measure('Brzina', set.speedKmh, ' km/h'),
      if (set.averageHeartRateBpm != null)
        _measure('Prosječni puls', set.averageHeartRateBpm, ' otk./min'),
      if (set.energyKcal != null) _measure('Energija', set.energyKcal, ' kcal'),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text('Serija ${index + 1}'), Text(details.join(' · '))],
      ),
    );
  }

  static String _measure(String label, num? value, [String unit = '']) =>
      '$label: ${value == null ? '—' : '${formatMeasurement(value)}$unit'}';
}
