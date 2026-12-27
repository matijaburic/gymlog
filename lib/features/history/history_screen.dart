import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/destination.dart';
import '../../shared/empty_panel.dart';
import '../profile/account_status.dart';
import '../sync/account_controller.dart';
import '../sync/workout_sync.dart';
import '../workout/storage/workout_store.dart';
import '../workout/completed_workout_editor.dart';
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

  final _deleting = <String>{};

  Future<void> _delete(WorkoutSession session, WorkoutAccess? access) async {
    bool active() =>
        mounted &&
        !(access?.closed ?? false) &&
        identical(ref.read(workoutAccessProvider), access) &&
        ref.read(accountTransitionProvider) == null;
    if (!active() || _deleting.contains(session.id)) return;
    final date = MaterialLocalizations.of(context)
        .formatFullDate(session.completedAt!.toLocal());
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Izbrisati trening?'),
        content: SingleChildScrollView(
          child: Text(
            '$date\n\n${access?.uid == null ? "Trening će biti uklonjen s ovog uređaja." : "Trening će biti uklonjen s ovog uređaja i sinkroniziranih novijih uređaja nakon sljedeće uspješne sinkronizacije."} Neće biti prikazan u povijesti, napretku ni prethodnim rezultatima. Ova se radnja ne može poništiti nakon brisanja.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Odustani'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Izbriši trening'),
          ),
        ],
      ),
    );
    if (confirm != true || !active()) return;
    setState(() => _deleting.add(session.id));
    try {
      await ref.read(deleteCompletedWorkoutProvider)(session, access);
      if (mounted && active()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              access?.uid == null ? 'Trening je obrisan.' : 'Trening je uklonjen. Brisanje u oblaku čeka sinkronizaciju.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted && active()) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Brisanje nije uspjelo. Osvježi povijest i pokušaj ponovno.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _deleting.remove(session.id));
    }
  }

  Future<void> _edit(WorkoutSession session, WorkoutAccess? access) async {
    if (!mounted ||
        (access?.closed ?? false) ||
        !identical(ref.read(workoutAccessProvider), access) ||
        ref.read(accountTransitionProvider) != null) {
      return;
    }
    final commit = ref.read(editCompletedWorkoutProvider);
    final saved = await showCompletedWorkoutEditor(
      context,
      session,
      access,
      (draft) => commit(session, draft, access),
    );
    if (saved == true &&
        mounted &&
        !(access?.closed ?? false) &&
        identical(ref.read(workoutAccessProvider), access)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            access?.uid == null
                ? 'Izmjene treninga su spremljene.'
                : 'Izmjene su spremljene na uređaju. Čekaju sinkronizaciju.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountProvider);
    final access = account.access;
    if (access == null && ref.watch(backendBootstrapProvider).configured) {
      return WorkoutAccountGate(status: account.status);
    }
    final pending = ref.watch(workoutPendingDeletionsProvider);
    final pendingCount = pending.isLoading ? 0 : pending.asData?.value ?? 0;
    final transitioning = ref.watch(accountTransitionProvider) != null;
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
              if (pendingCount > 0) ...[
                Text('Treninzi koji čekaju brisanje u oblaku: $pendingCount'),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: transitioning
                        ? null
                        : () => ref
                              .read(workoutSyncProvider)
                              ?.request(reconcile: true, deliberate: true),
                    child: const Text('Ponovno sinkroniziraj brisanje'),
                  ),
                ),
              ],
              if ((sync?.count(WorkoutSyncState.deletedQuarantined) ?? 0) > 0)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Obrisani treninzi sa spornim lokalnim podacima više se ne prikazuju. Sporni podaci su zaštićeni i ne sinkroniziraju se.',
                  ),
                ),
              if ((sync?.count(WorkoutSyncState.editPending) ?? 0) > 0) ...[
                const Text('Izmjene treninga čekaju sinkronizaciju u oblaku.'),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: transitioning
                        ? null
                        : () => ref
                              .read(workoutSyncProvider)
                              ?.request(reconcile: true, deliberate: true),
                    child: const Text('Ponovno sinkroniziraj izmjene'),
                  ),
                ),
              ],
              if ((sync?.count(WorkoutSyncState.editConflict) ?? 0) > 0)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Neke izmjene nisu sinkronizirane zbog sukoba podataka. Obje verzije su sačuvane; takvi zapisi se ne koriste za napredak ni prethodne rezultate.',
                  ),
                ),
              if (sync?.deletionConflicts.isNotEmpty ?? false)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Neki treninzi nisu obrisani zbog sukoba podataka. Podaci su sačuvani.',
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
                  onDelete:
                      transitioning ||
                          _deleting.contains(session.id) ||
                          (sync?.records[session.id]?.conflicting ?? false) ||
                          sync?.records[session.id] ==
                              WorkoutSyncState.editPending
                      ? null
                      : () => _delete(session, access),
                  onEdit:
                      transitioning ||
                          _deleting.contains(session.id) ||
                          (sync?.records[session.id]?.editingBlocked ?? false)
                      ? null
                      : () => _edit(session, access),
                ),
            ],
          ),
        );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    super.key,
    required this.session,
    this.status,
    this.onDelete,
    this.onEdit,
  });

  final WorkoutSession session;
  final WorkoutSyncState? status;
  final VoidCallback? onDelete;
  final VoidCallback? onEdit;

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
          const Divider(),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Uredi trening'),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Izbriši trening'),
            ),
          ),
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
