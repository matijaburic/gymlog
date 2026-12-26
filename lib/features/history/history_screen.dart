import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/destination.dart';
import '../../shared/empty_panel.dart';
import '../profile/account_status.dart';
import '../sync/account_controller.dart';
import '../sync/workout_sync.dart';
import '../workout/storage/workout_store.dart';
import '../workout/workout_controller.dart';
import '../workout/workout_measurement_labels.dart';
import '../workout/workout_session.dart';

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref
              .read(workoutSyncProvider)
              ?.request(reconcile: true, historyEntry: true),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountProvider);
    final access = account.access;
    if (access == null && ref.watch(backendBootstrapProvider).configured) {
      return WorkoutAccountGate(status: account.status);
    }
    final liveSync = ref.watch(syncViewProvider).asData?.value;
    final sync = access?.uid == null
        ? null
        : identical(access, liveSync?.access)
        ? liveSync
        : const SyncView();
    return ref
        .watch(workoutHistoryProvider)
        .when(
          skipLoadingOnRefresh: false,
          skipLoadingOnReload: false,
          loading: () => const Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Učitavanje povijesti treninga',
            ),
          ),
          error: (error, _) => Column(
            children: [
              EmptyPanel(
                icon: Icons.error_outline,
                title: 'Povijest treninga nije dostupna',
                message: error is BlockedWorkoutUpgrade
                    ? 'Zatvori druge kartice GymLoga i pokušaj ponovno.'
                    : error is OutdatedWorkoutStorage
                    ? 'Ponovno učitaj stranicu za pristup novijoj pohrani treninga.'
                    : 'Provjeri pohranu i pokušaj ponovno.',
              ),
              TextButton(
                onPressed: () => ref.invalidate(workoutHistoryProvider),
                child: const Text('Pokušaj ponovno'),
              ),
            ],
          ),
          data: (sessions) => Column(
            key: ObjectKey(access),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (sync != null &&
                  (sync.recovery != RecoveryStatus.restored ||
                      sessions.isEmpty))
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(recoveryLabel(sync.recovery)!),
                  ),
                ),
              if (sync?.deferredFractional.isNotEmpty ?? false)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(fractionalSyncWaitingLabel),
                ),
              if (sync?.deferredAdvanced.isNotEmpty ?? false)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(advancedSyncWaitingLabel),
                ),
              if (sync?.recovery == RecoveryStatus.incomplete)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: () => ref
                        .read(workoutSyncProvider)
                        ?.request(reconcile: true, deliberate: true),
                    child: const Text('Pokušaj ponovno'),
                  ),
                ),
              if (sessions.isEmpty &&
                  (sync == null || sync.recovery == RecoveryStatus.restored))
                EmptyPanel(
                  icon: Destination.history.icon,
                  title: 'Još nema treninga',
                  message: 'Ovdje ćeš moći pregledati sve završene treninge.',
                ),
              for (final session in sessions)
                _SessionCard(
                  key: ValueKey(session.id),
                  session: session,
                  status: sync?.records[session.id],
                ),
            ],
          ),
        );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({super.key, required this.session, this.status});

  final WorkoutSession session;
  final WorkoutSyncState? status;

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
        subtitle: Text(
          status == null ? time : '$time · ${workoutSyncLabel(status!)}',
        ),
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
      measurementLabel('Težina', set.weightKg, ' kg'),
      measurementLabel('Ponavljanja', set.repetitions),
      ...additionalMeasurementLabels(set),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text('Serija ${index + 1}'), Text(details.join(' · '))],
      ),
    );
  }
}
