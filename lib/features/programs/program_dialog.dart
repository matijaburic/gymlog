import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../history/history_workout_summary.dart';
import '../sync/account_controller.dart';
import '../trainer/trainer_panel.dart';
import '../workout/exercise_catalog.dart';
import '../workout/workout_controller.dart';
import '../workout/workout_repository.dart';
import 'program_store.dart';
import 'linked_programs.dart';
import 'plan_sync.dart';
import 'template_dialog.dart';
import 'template_store.dart';
import 'training_program.dart';
import 'workout_template.dart';

final _dayPublicationProvider = FutureProvider.autoDispose
    .family<bool, WorkoutAccess>((ref, access) async {
      final source = ref.watch(backendBootstrapProvider).backend?.accounts;
      if (source is! LinkedProgramSource ||
          access.coaching == null ||
          access.uid == null) {
        return false;
      }
      void check() {
        access.check();
        if (!ref.mounted ||
            !identical(ref.read(workoutAccessProvider), access) ||
            ref.read(accountProvider).status != AccountStatus.authorized ||
            ref.read(accountTransitionProvider) != null) {
          throw const SyncCancelled();
        }
      }

      check();
      final value = await (source as LinkedProgramSource).canPublishPlanDays(
        access.uid!,
        check,
      );
      check();
      return value;
    });

typedef AssignedWorkoutStart = ({WorkoutTemplate plan, String workoutId});

Future<AssignedWorkoutStart?> showTrainingPrograms(
  BuildContext context,
  WorkoutAccess access, {
  required bool canStart,
}) => showDialog<AssignedWorkoutStart>(
  context: context,
  builder: (_) => _ProgramGuard(
    access: access,
    builder: (_) => _ProgramList(access: access, canStart: canStart),
  ),
);

class _ProgramGuard extends ConsumerStatefulWidget {
  const _ProgramGuard({required this.access, required this.builder});
  final WorkoutAccess access;
  final WidgetBuilder builder;
  @override
  ConsumerState<_ProgramGuard> createState() => _ProgramGuardState();
}

class _ProgramGuardState extends ConsumerState<_ProgramGuard> {
  bool _retired = false;
  @override
  Widget build(BuildContext context) {
    _retired |=
        widget.access.closed ||
        !identical(ref.watch(workoutAccessProvider), widget.access) ||
        ref.watch(accountTransitionProvider) != null;
    if (!_retired && widget.access.coaching == null) {
      final roster = ref.watch(
        trainerRosterProvider((access: widget.access, includeClients: false)),
      );
      if (roster.isLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      _retired |= roster.asData?.value.trainer != true;
    }
    if (_retired) {
      return AlertDialog(
        title: const Text('Pristup je promijenjen'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Zatvori'),
          ),
        ],
      );
    }
    return widget.builder(context);
  }
}

class _ProgramList extends ConsumerStatefulWidget {
  const _ProgramList({required this.access, required this.canStart});
  final WorkoutAccess access;
  final bool canStart;
  @override
  ConsumerState<_ProgramList> createState() => _ProgramListState();
}

class _ProgramListState extends ConsumerState<_ProgramList> {
  bool _busy = false;
  String? _error;
  bool get _active =>
      mounted &&
      !widget.access.closed &&
      identical(ref.read(workoutAccessProvider), widget.access) &&
      ref.read(accountTransitionProvider) == null;
  Future<void> _edit(TrainingProgram? p) => showDialog<void>(
    context: context,
    builder: (_) => _ProgramGuard(
      access: widget.access,
      builder: (_) => _ProgramEditor(access: widget.access, initial: p),
    ),
  );
  Future<void> _assign(TrainingProgram p) async {
    if (!_active || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ProgramGuard(
        access: widget.access,
        builder: (context) => AlertDialog(
          title: const Text('Dodijeli program'),
          content: Text(
            '${p.name}\nKlijent: ${widget.access.coaching!.name}\nDodijeljena kopija neće se mijenjati uređivanjem predloška ili programa.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Odustani'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Dodijeli'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !_active) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(programStoreProvider(widget.access)).assign(p);
      if (_active) ref.invalidate(programLibraryProvider(widget.access));
    } catch (_) {
      if (_active) {
        setState(() => _error = 'Program nije dodijeljen. Pokušaj ponovno.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _publishDays(AssignedProgram assignment) async {
    final source = ref.read(backendBootstrapProvider).backend?.accounts;
    if (!_active ||
        _busy ||
        source is! LinkedProgramSource ||
        widget.access.coaching?.clientId != assignment.clientId ||
        widget.access.uid != assignment.trainerUid) {
      return;
    }
    void check() {
      if (!_active ||
          ref.read(accountProvider).status != AccountStatus.authorized) {
        throw const SyncCancelled();
      }
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      check();
      // Synchronize first and publish only the exact immutable server snapshot.
      final assigned = await ref
          .read(programStoreProvider(widget.access))
          .assignments();
      check();
      final current = assigned.where((a) => a.id == assignment.id).firstOrNull;
      if (current == null) throw const CloudPlanConflict();
      await (source as LinkedProgramSource).publishPlanDays(current, check);
      check();
      setState(
        () => _error = 'Dani programa spremni su za povezani račun klijenta.',
      );
    } catch (_) {
      if (_active) {
        setState(() => _error = 'Objava dana nije potvrđena. Pokušaj ponovno.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(programLibraryProvider(widget.access));
    final publishDays =
        ref.watch(_dayPublicationProvider(widget.access)).asData?.value == true;
    final syncStore = ref.watch(programStoreProvider(widget.access));
    // The History provider is scoped to the same exact selected subject.
    final history = widget.access.coaching == null
        ? null
        : ref.watch(assignedWorkoutHistoryProvider(widget.access));
    final snapshot = history?.asData?.value;
    final recorded = snapshot?.completed;
    final name = widget.access.coaching?.name;
    final catalog = ref.watch(exerciseCatalogProvider);
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Programi treninga'),
          leading: IconButton(
            tooltip: 'Zatvori',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    name == null ? 'Moji programi' : 'Klijent: $name',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  Text(
                    publishDays
                        ? 'Povezanom klijentu možeš objaviti dane programa.'
                        : 'Klijentski račun još nema pristup planu.',
                  ),
                  if (_error != null) Text(_error!),
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _edit(null),
                    icon: const Icon(Icons.add),
                    label: const Text('Novi program'),
                  ),
                  library.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (_, _) => TextButton(
                      onPressed: () =>
                          ref.invalidate(programLibraryProvider(widget.access)),
                      child: const Text('Pokušaj ponovno'),
                    ),
                    data: (data) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Programi: ${planSyncLabel(syncStore.libraryOutcome)}',
                        ),
                        if (name != null)
                          Text(
                            'Dodjele: ${planSyncLabel(syncStore.clientOutcome)}',
                          ),
                        if (syncStore.librarySync != null)
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => ref.invalidate(
                                    programLibraryProvider(widget.access),
                                  ),
                            child: const Text('Ponovno sinkroniziraj programe'),
                          ),
                        if (name != null)
                          Text(
                            'Dodijeljeni programi',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        if (name != null && data.assigned.isEmpty)
                          const Text('Nema dodijeljenih programa.'),
                        for (final assignment in data.assigned)
                          Card(
                            child: ExpansionTile(
                              title: Text(assignment.program.name),
                              subtitle: recorded == null
                                  ? const Text('Rezultati još nisu dostupni')
                                  : Text(
                                      '${assignment.completedDays(recorded)} / ${assignment.program.days.length} završeno',
                                    ),
                              children: [
                                if (publishDays)
                                  OutlinedButton.icon(
                                    onPressed: _busy
                                        ? null
                                        : () => _publishDays(assignment),
                                    icon: const Icon(
                                      Icons.cloud_upload_outlined,
                                    ),
                                    label: const Text(
                                      'Objavi dane za klijenta',
                                    ),
                                  ),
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
                                            in day.plan.exercises)
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(exercise.exerciseName),
                                              PlannedExerciseSummary(
                                                exercise: exercise,
                                              ),
                                            ],
                                          ),
                                        if (recorded == null)
                                          const Text(
                                            'Provjeri sinkronizaciju povijesti prije početka.',
                                          )
                                        else if (assignment.actualFor(
                                              day,
                                              recorded,
                                            )
                                            case final actual?) ...[
                                          const Text(
                                            'Stvarno odrađeno',
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          if (snapshot!.pendingIds.contains(
                                            actual.id,
                                          ))
                                            const Text(
                                              'Rezultat čeka sinkronizaciju',
                                            ),
                                          HistoryWorkoutSummary(
                                            session: actual,
                                          ),
                                        ] else if (snapshot!.occupiedIds
                                            .contains(
                                              assignment.workoutIds[day.id],
                                            ))
                                          const Text(
                                            'Trening nije dostupan (izbrisan ili u sukobu).',
                                          )
                                        else
                                          FilledButton(
                                            onPressed:
                                                !widget.canStart ||
                                                    _busy ||
                                                    !day.plan.canStartWith(
                                                      catalog,
                                                    )
                                                ? null
                                                : () => Navigator.pop(context, (
                                                    plan: day.plan,
                                                    workoutId: assignment
                                                        .workoutIds[day.id]!,
                                                  )),
                                            child: const Text(
                                              'Započni dan programa',
                                            ),
                                          ),
                                        const Divider(),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 16),
                        Text(
                          'Moji višekratni programi',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        if (data.programs.isEmpty)
                          const Text(
                            'Nema programa. Prvo izradi predloške za dane treninga.',
                          ),
                        for (final p in data.programs)
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    p.name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                  Text('${p.days.length} dana'),
                                  Wrap(
                                    spacing: 8,
                                    children: [
                                      TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _edit(p),
                                        child: const Text('Uredi program'),
                                      ),
                                      if (name != null)
                                        FilledButton(
                                          onPressed: _busy
                                              ? null
                                              : () => _assign(p),
                                          child: const Text(
                                            'Dodijeli klijentu',
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProgramEditor extends ConsumerStatefulWidget {
  const _ProgramEditor({required this.access, required this.initial});
  final WorkoutAccess access;
  final TrainingProgram? initial;
  @override
  ConsumerState<_ProgramEditor> createState() => _ProgramEditorState();
}

class _ProgramEditorState extends ConsumerState<_ProgramEditor> {
  late final _id = widget.initial?.id ?? newWorkoutId();
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _days = [...?widget.initial?.days];
  bool _saving = false;
  String? _error;
  bool get _active =>
      mounted &&
      !widget.access.closed &&
      identical(ref.read(workoutAccessProvider), widget.access) &&
      ref.read(accountTransitionProvider) == null;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _move(int i, int d) => setState(() {
    final day = _days.removeAt(i);
    _days.insert(i + d, day);
  });
  Future<void> _newDay() async {
    if (!_active || _saving || _days.length >= 100) return;
    final plan = await showProgramDayPlan(context, widget.access);
    if (!_active || plan == null || _saving || _days.length >= 100) return;
    setState(
      () => _days.add(
        ProgramDay(id: newWorkoutId(), name: plan.name, plan: plan),
      ),
    );
  }

  bool get _valid =>
      _name.text.trim().isNotEmpty &&
      _days.isNotEmpty &&
      _days.every((day) => day.name.trim().isNotEmpty);

  Future<void> _save(ProgramStore store) async {
    if (!_active || _saving || !_valid) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await store.save(
        TrainingProgram(id: _id, name: _name.text, days: _days),
        expected: widget.initial,
      );
      if (!mounted || !_active) return;
      ref.invalidate(programLibraryProvider(widget.access));
      Navigator.pop(context);
    } catch (_) {
      if (_active) setState(() => _error = 'Provjeri naziv i dane programa.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(programStoreProvider(widget.access));
    final templates = ref.watch(templatesProvider(widget.access));
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.initial == null ? 'Novi program' : 'Uredi program',
          ),
          leading: IconButton(
            tooltip: 'Zatvori',
            onPressed: _saving ? null : () => Navigator.pop(context),
            icon: const Icon(Icons.close),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _saving || !_valid ? null : () => _save(store),
                    child: const Text('Spremi program'),
                  ),
                ),
              ),
            ),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                key: const ValueKey('program-editor-scroll'),
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'Dodaj dane treninga i odaberi vježbe za svaki dan. Možeš koristiti i spremljeni predložak.',
                  ),
                  TextField(
                    controller: _name,
                    maxLength: 120,
                    decoration: const InputDecoration(
                      labelText: 'Naziv programa',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  FilledButton.icon(
                    onPressed: _saving || _days.length >= 100 ? null : _newDay,
                    icon: const Icon(Icons.add),
                    label: const Text('Složi novi dan treninga'),
                  ),
                  templates.when(
                    loading: () => const LinearProgressIndicator(),
                    error: (_, _) => TextButton(
                      onPressed: () =>
                          ref.invalidate(templatesProvider(widget.access)),
                      child: const Text('Pokušaj ponovno'),
                    ),
                    data: (items) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (items.any((t) => !t.archived))
                          const Text('Ili dodaj iz spremljenog predloška:'),
                        for (final plan in items.where((t) => !t.archived))
                          OutlinedButton.icon(
                            onPressed: _days.length >= 100 || _saving
                                ? null
                                : () => setState(
                                    () => _days.add(
                                      ProgramDay(
                                        id: newWorkoutId(),
                                        name: 'Dan ${_days.length + 1}',
                                        plan: plan,
                                      ),
                                    ),
                                  ),
                            icon: const Icon(Icons.add),
                            label: Text('Dodaj dan: ${plan.name}'),
                          ),
                      ],
                    ),
                  ),
                  for (final (i, day) in _days.indexed)
                    Card(
                      key: ValueKey(day.id),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          children: [
                            TextFormField(
                              initialValue: day.name,
                              maxLength: 120,
                              decoration: const InputDecoration(
                                labelText: 'Naziv dana',
                              ),
                              onChanged: (name) => setState(
                                () => _days[i] = ProgramDay(
                                  id: day.id,
                                  name: name,
                                  plan: day.plan,
                                ),
                              ),
                            ),
                            Text(day.plan.name),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                IconButton(
                                  tooltip: 'Pomakni dan gore',
                                  onPressed: i == 0 || _saving
                                      ? null
                                      : () => _move(i, -1),
                                  icon: const Icon(Icons.arrow_upward),
                                ),
                                IconButton(
                                  tooltip: 'Pomakni dan dolje',
                                  onPressed: i == _days.length - 1 || _saving
                                      ? null
                                      : () => _move(i, 1),
                                  icon: const Icon(Icons.arrow_downward),
                                ),
                                IconButton(
                                  tooltip: 'Ukloni dan',
                                  onPressed: _saving
                                      ? null
                                      : () => setState(() => _days.removeAt(i)),
                                  icon: const Icon(Icons.remove_circle_outline),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_error != null) Text(_error!),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
