import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../sync/account_controller.dart';
import '../workout/workout_controller.dart' show accountTransitionProvider;
import '../trainer/coaching_link.dart';
import 'linked_programs.dart';
import 'linked_workouts.dart';
import 'linked_workout_editor.dart';
import 'linked_local_drains.dart';
import '../workout/workout_session.dart';
import '../workout/storage/workout_store.dart';
import '../history/history_workout_summary.dart';
import 'template_dialog.dart';
import 'training_program.dart';

/// Private server-only plan view. Never caches another actor's plan in
/// personal storage, and immediately hides it on account/background changes.
class LinkedProgramDialog extends ConsumerStatefulWidget {
  const LinkedProgramDialog({
    super.key,
    required this.access,
    required this.membership,
    required this.source,
  });
  final WorkoutAccess access;
  final CoachingMembership membership;
  final LinkedProgramSource source;
  @override
  ConsumerState<LinkedProgramDialog> createState() =>
      _LinkedProgramDialogState();
}

class _LinkedProgramDialogState extends ConsumerState<LinkedProgramDialog>
    with WidgetsBindingObserver {
  LinkedPlanAccess? _permission;
  List<AssignedProgram> _assignments = const [];
  List<WorkoutSession> _actualHistory = const [];
  bool _executionEnabled = false;
  Map<String, StoredWorkout> _localRecords = const {};
  bool _busy = false, _retired = false, _loaded = false, _editing = false;
  String? _message;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && mounted) {
      _generation++;
      setState(() {
        _retired = true;
        _permission = null;
        _assignments = const [];
        _actualHistory = const [];
        _executionEnabled = false;
        _localRecords = const {};
      });
    }
  }

  void _check(int generation) {
    widget.access.check();
    if (!mounted ||
        _retired ||
        generation != _generation ||
        widget.access.uid != widget.membership.clientUid ||
        !identical(ref.read(personalWorkoutAccessProvider), widget.access) ||
        ref.read(accountProvider).status != AccountStatus.authorized ||
        ref.read(accountTransitionProvider) != null) {
      throw const SyncCancelled();
    }
  }

  Future<void> _refresh({bool? consent}) async {
    if (_busy || _retired) return;
    final generation = ++_generation;
    void check() => _check(generation);
    setState(() {
      _busy = true;
      _message = null;
      _assignments = const [];
      _actualHistory = const [];
      _localRecords = const {};
      _executionEnabled = false;
      _permission = null;
      _loaded = false;
    });
    try {
      check();
      final uid = widget.access.uid!;
      if (consent != null) {
        await widget.source.setLinkedPlanConsent(
          uid,
          widget.membership,
          consent,
          check,
        );
      }
      check();
      final permission = await widget.source.linkedPlanAccess(
        uid,
        widget.membership,
        check,
      );
      check();
      // A trainer-side plan denial must not hide an independently verified
      // client-owned consent control. Never keep its failed plan snapshot.
      setState(() => _permission = permission);
      final assignments = permission.available && permission.consented
          ? await widget.source.readLinkedPrograms(
              uid,
              widget.membership,
              check,
            )
          : <AssignedProgram>[];
      check();
      final writer = widget.source;
      final actuals =
          permission.available &&
              permission.consented &&
              writer is LinkedWorkoutSource
          ? await (writer as LinkedWorkoutSource).readLinkedActualHistory(
              uid,
              widget.membership,
              check,
            )
          : <WorkoutSession>[];
      check();
      final local =
          permission.available &&
              permission.consented &&
              writer is LinkedWorkoutSource
          ? await linkedQueue(ref, widget.membership).records()
          : <String, StoredWorkout>{};
      check();
      final executionEnabled =
          permission.available &&
          permission.consented &&
          writer is LinkedWorkoutSource &&
          await (writer as LinkedWorkoutSource).canExecuteLinkedWorkouts(
            uid,
            check,
          );
      check();
      setState(() {
        _executionEnabled = executionEnabled;
        _permission = permission;
        _assignments = assignments;
        _actualHistory = actuals;
        _localRecords = local;
        _loaded = true;
      });
    } on SyncCancelled {
      return;
    } catch (_) {
      if (mounted && !_retired && generation == _generation) {
        setState(
          () => _message =
              'Pristup programima nije potvrđen. Provjeri vezu ili dopuštenje.',
        );
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  Future<void> _consent(bool enabled) async {
    if (_busy || _retired) return;
    if (enabled) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Dopusti samostalno treniranje'),
          content: const Text(
            'Omogućuje pregled dodijeljenih programa i samostalni unos kad je dostupan. Tvoji osobni treninzi ostaju privatni. Dopuštenje možeš opozvati.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Odustani'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Dopusti'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted || _retired) return;
    }
    await _refresh(consent: enabled);
  }

  Future<void> _execute(AssignedProgram assignment, ProgramDay day) async {
    final writer = widget.source;
    if (_busy ||
        _retired ||
        !_executionEnabled ||
        writer is! LinkedWorkoutSource) {
      return;
    }
    final generation = ++_generation;
    void check() => _check(generation);
    setState(() {
      _busy = true;
      _message = null;
    });
    final drains = ref.read(linkedLocalDrainsProvider.notifier);
    LinkedLocalLease? lease;
    try {
      check();
      if (!linkedEditorActive(ref, widget.access)) throw const SyncCancelled();
      final q = linkedQueue(ref, widget.membership);
      lease = drains.acquire(
        linkedStorageKey(ref, widget.membership),
        widget.access,
      );
      final workoutId = assignment.workoutIds[day.id]!;
      final local = (await q.records())[workoutId];
      check();
      if (local?.state == WorkoutSyncState.pending) {
        await q.syncOne(
          workoutId,
          assignment,
          writer as LinkedWorkoutSource,
          check,
        );
      } else if (local != null) {
        setState(() => _message = 'Ovaj trening već ima lokalni rezultat.');
      } else {
        final target = await (writer as LinkedWorkoutSource)
            .prepareLinkedWorkout(
              widget.access.uid!,
              widget.membership,
              assignment,
              day.id,
              check,
            );
        check();
        if (target.occupied) {
          setState(
            () => _message = 'Trening je već odrađen ili nije dostupan.',
          );
        } else {
          await linkedIndex(
            ref,
            widget.access.uid!,
          ).remember(widget.membership);
          check();
          await q.start(assignment, day, target, check);
          check();
          if (!mounted) return;
          setState(() => _editing = true);
          final complete = await openLinkedWorkoutEditor(
            context,
            LinkedEditorScope(
              widget.access,
              q,
              lease,
              freshPlan: true,
              previous: _actualHistory,
            ),
          );
          check();
          if (mounted) setState(() => _editing = false);
          if (complete == true) {
            await q.syncOne(
              workoutId,
              assignment,
              writer as LinkedWorkoutSource,
              check,
            );
          }
        }
      }
    } catch (_) {
      if (mounted && !_retired && generation == _generation) {
        setState(
          () => _message = 'Trening nije potvrđen. Lokalni uneseni rezultati ostaju spremljeni.',
        );
      }
    } finally {
      if (lease != null) await drains.release(lease);
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
    if (mounted && !_retired && generation == _generation) {
      refreshLinkedRecovery(ref, widget.access);
      final message = _message;
      await _refresh();
      if (mounted && !_retired && message != null) {
        setState(() => _message ??= message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountProvider);
    _retired |=
        widget.access.closed ||
        !identical(account.access, widget.access) ||
        account.status != AccountStatus.authorized ||
        ref.watch(accountTransitionProvider) != null;
    final permission = _retired ? null : _permission;
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Dodijeljeni programi'),
          leading: IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close),
            tooltip: 'Zatvori',
          ),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_retired)
                    const Text(
                      'Pristup je promijenjen. Otvori programe ponovno.',
                    )
                  else ...[
                    if (_busy && !_editing) const LinearProgressIndicator(),
                    if (_message != null) Text(_message!),
                    if (permission?.revoked == true)
                      const Text('Pristup je opozvan.')
                    else if (permission != null) ...[
                      if (permission.available && !permission.consented)
                        FilledButton(
                          onPressed: _busy ? null : () => _consent(true),
                          child: const Text('Dopusti samostalno treniranje'),
                        ),
                      if (permission.consented)
                        OutlinedButton(
                          onPressed: _busy ? null : () => _consent(false),
                          child: const Text(
                            'Opozovi dopuštenje za samostalno treniranje',
                          ),
                        ),
                      if (!permission.available)
                        const Text('Samostalno treniranje još nije dostupno.'),
                      if (permission.available &&
                          permission.consented &&
                          _loaded &&
                          _assignments.isEmpty)
                        const Text('Nema dodijeljenih programa.'),
                      for (final assignment in _assignments)
                        Card(
                          child: ExpansionTile(
                            key: PageStorageKey((
                              'linked-assignment',
                              assignment.id,
                            )),
                            title: Text(assignment.program.name),
                            subtitle: Text(
                              '${assignment.completedDays(_actualHistory)} / ${assignment.program.days.length} završeno',
                            ),
                            children: [
                              for (final day in assignment.program.days)
                                Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        day.name,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                      for (final exercise
                                          in day.plan.exercises) ...[
                                        Text(exercise.exerciseName),
                                        PlannedExerciseSummary(
                                          exercise: exercise,
                                        ),
                                      ],
                                      if (assignment.actualFor(
                                            day,
                                            _actualHistory,
                                          )
                                          case final actual?) ...[
                                        const Text('Stvarno odrađeno'),
                                        HistoryWorkoutSummary(session: actual),
                                      ],
                                      if (_localRecords[assignment
                                                  .workoutIds[day.id]]
                                              ?.state ==
                                          WorkoutSyncState.conflict)
                                        const Text(
                                          'Sukob rezultata · lokalni zapis sačuvan',
                                        )
                                      else if (_executionEnabled &&
                                          widget.source
                                              is LinkedWorkoutSource &&
                                          (assignment.actualFor(
                                                    day,
                                                    _actualHistory,
                                                  ) ==
                                                  null ||
                                              _localRecords[assignment
                                                          .workoutIds[day.id]]
                                                      ?.state ==
                                                  WorkoutSyncState.pending))
                                        FilledButton(
                                          onPressed: _busy
                                              ? null
                                              : () => _execute(assignment, day),
                                          child: Text(
                                            _localRecords[assignment
                                                            .workoutIds[day.id]]
                                                        ?.state ==
                                                    WorkoutSyncState.pending
                                                ? 'Ponovno sinkroniziraj'
                                                : 'Započni dan programa',
                                          ),
                                        ),
                                      const Divider(),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                    TextButton(
                      onPressed: _busy ? null : () => _refresh(),
                      child: const Text('Osvježi programe'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
