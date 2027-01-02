import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/destination.dart';
import '../../shared/empty_panel.dart';
import '../profile/account_status.dart';
import '../programs/template_dialog.dart';
import '../sync/account_controller.dart';
import '../sync/workout_sync.dart';
import '../workout/completed_workout_editor.dart';
import '../import/workout_import_dialog.dart';
import '../workout/storage/workout_store.dart';
import '../workout/workout_controller.dart';
import '../workout/workout_session.dart';
import 'history_workout_summary.dart';
import '../trainer/trainer_feedback.dart';
import '../trainer/personal_workout_share_dialog.dart';
import '../trainer/personal_workout_sharing.dart';
import '../trainer/trainer_feedback_dialog.dart';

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
    final access = ref.watch(workoutAccessProvider);
    if (access == null && ref.watch(backendBootstrapProvider).configured) {
      return WorkoutAccountGate(status: account.status);
    }
    final shareTargets =
        access != null && access.coaching == null && access.uid != null
        ? ref.watch(personalShareTargetsProvider(access))
        : null;
    final canShare =
        !((shareTargets?.isLoading) ?? false) &&
        (shareTargets?.asData?.value.isNotEmpty ?? false);
    final coachShares = access != null && access.coaching != null
        ? ref.watch(sharedPersonalHistoryProvider(access))
        : null;
    final sharedRows = coachShares?.isLoading == true
        ? const <SharedPersonalWorkout>[]
        : coachShares?.asData?.value ?? const <SharedPersonalWorkout>[];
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
          data: (sessions) {
            final combined = combineSharedPersonalHistory(sessions, sharedRows);
            return Column(
              key: ObjectKey(access),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    onPressed: transitioning
                        ? null
                        : () => showWorkoutImport(context, ref, access),
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Uvezi treninge'),
                  ),
                ),
                if (shareTargets?.hasError == true)
                  TextButton(
                    onPressed: transitioning
                        ? null
                        : () => ref.invalidate(
                            personalShareTargetsProvider(access!),
                          ),
                    child: const Text('Ponovno učitaj trenere za dijeljenje'),
                  ),
                if (canShare && sessions.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: transitioning
                        ? null
                        : () => showPersonalWorkoutSharing(
                            context,
                            access!,
                            sessions,
                          ),
                    icon: const Icon(Icons.share_outlined),
                    label: Text(
                      shareTargets?.asData?.value.any(
                                (target) => target.canCreate,
                              ) ==
                              true
                          ? 'Podijeli postojeće treninge'
                          : 'Upravljaj dijeljenjem treninga',
                    ),
                  ),
                if (coachShares != null) ...[
                  if (coachShares.isLoading) const LinearProgressIndicator(),
                  if (coachShares.hasError)
                    const Text(
                      'Podijeljeni treninzi klijenta trenutno nisu dostupni.',
                    ),
                  TextButton(
                    onPressed: transitioning
                        ? null
                        : () => ref.invalidate(
                            sharedPersonalHistoryProvider(access!),
                          ),
                    child: const Text('Osvježi podijeljene treninge'),
                  ),
                ],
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
                  const Text(
                    'Izmjene treninga čekaju sinkronizaciju u oblaku.',
                  ),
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
                if (combined.isEmpty &&
                    (sync == null || sync.recovery == RecoveryStatus.restored))
                  EmptyPanel(
                    icon: Destination.history.icon,
                    title: 'Još nema treninga',
                    message: 'Ovdje ćeš moći pregledati sve završene treninge.',
                  ),
                for (final session in combined)
                  if (isSharedPersonalView(session))
                    _SessionCard(
                      key: ValueKey(session.id),
                      session: session,
                      sharedPersonal: true,
                    )
                  else
                    _SessionCard(
                      key: ValueKey(session.id),
                      session: session,
                      status: sync?.records[session.id],
                      onShare:
                          canShare &&
                              !transitioning &&
                              !_deleting.contains(session.id)
                          ? () => showPersonalWorkoutSharing(context, access!, [
                              session,
                            ])
                          : null,
                      onFeedback:
                          access?.coaching != null &&
                              !transitioning &&
                              account.status == AccountStatus.authorized &&
                              ref
                                      .read(backendBootstrapProvider)
                                      .backend
                                      ?.accounts
                                  is TrainerFeedbackSource &&
                              sync?.records[session.id] ==
                                  WorkoutSyncState.confirmed
                          ? () => openTrainerFeedback(context, access!, session)
                          : null,
                      onDelete:
                          session.linkedAuthor != null ||
                              transitioning ||
                              _deleting.contains(session.id) ||
                              (sync?.records[session.id]?.conflicting ??
                                  false) ||
                              sync?.records[session.id] ==
                                  WorkoutSyncState.editPending
                          ? null
                          : () => _delete(session, access),
                      onCopy:
                          transitioning ||
                              _deleting.contains(session.id) ||
                              (sync?.records[session.id]?.editingBlocked ??
                                  false) ||
                              session.exercises.isEmpty
                          ? null
                          : () =>
                                copyWorkoutToTemplate(context, access, session),
                      onEdit:
                          session.linkedAuthor != null ||
                              transitioning ||
                              _deleting.contains(session.id) ||
                              (sync?.records[session.id]?.editingBlocked ??
                                  false)
                          ? null
                          : () => _edit(session, access),
                    ),
              ],
            );
          },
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
    this.onCopy,
    this.onFeedback,
    this.onShare,
    this.sharedPersonal = false,
  });

  final WorkoutSession session;
  final WorkoutSyncState? status;
  final VoidCallback? onDelete;
  final VoidCallback? onEdit;
  final VoidCallback? onCopy;
  final VoidCallback? onFeedback;
  final VoidCallback? onShare;
  final bool sharedPersonal;

  @override
  Widget build(BuildContext context) {
    final completed = session.completedAt!.toLocal();
    final locale = MaterialLocalizations.of(context);
    return Card(
      color: Theme.of(context).colorScheme.surfaceContainer,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        title: Text(locale.formatFullDate(completed)),
        subtitle: sharedPersonal
            ? const Text('Podijelio klijent')
            : status == null
            ? null
            : Text(workoutSyncLabel(status!)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HistoryWorkoutSummary(session: session),
          if (!sharedPersonal) ...[
            const Divider(),
            if (onShare != null)
              TextButton.icon(
                onPressed: onShare,
                icon: const Icon(Icons.share_outlined),
                label: const Text('Dijeljenje s trenerom'),
              ),
            if (onFeedback != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: onFeedback,
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: const Text('Povratne informacije'),
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: onCopy,
                icon: const Icon(Icons.copy),
                label: const Text('Spremi kao predložak'),
              ),
            ),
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
        ],
      ),
    );
  }
}
