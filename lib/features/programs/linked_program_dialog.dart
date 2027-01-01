import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../sync/account_controller.dart';
import '../workout/workout_controller.dart' show accountTransitionProvider;
import '../trainer/coaching_link.dart';
import 'linked_programs.dart';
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
  bool _busy = false, _retired = false, _loaded = false;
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
      setState(() {
        _permission = permission;
        _assignments = assignments;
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
                    if (_busy) const LinearProgressIndicator(),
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
                            title: Text(assignment.program.name),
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
