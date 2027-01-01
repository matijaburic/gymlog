import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../sync/account_controller.dart';
import '../workout/editor_profile.dart';
import '../workout/exercise.dart';
import '../workout/exercise_catalog.dart';
import '../workout/exercise_picker.dart';
import '../workout/workout_controller.dart';
import '../workout/workout_draft.dart';
import '../workout/workout_measurement_labels.dart';
import '../workout/workout_repository.dart';
import '../workout/workout_session.dart';
import 'template_store.dart';
import 'plan_sync.dart';
import 'workout_template.dart';

Future<WorkoutTemplate?> showWorkoutTemplates(
  BuildContext context,
  WorkoutAccess? access, {
  bool canStart = true,
}) => showDialog<WorkoutTemplate>(
  context: context,
  builder: (_) => _Guard(
    access: access,
    builder: (_) => _TemplateList(access, canStart: canStart),
  ),
);

/// Reuse the planned measurement editor inside a program without creating a
/// separate reusable template. The caller owns the returned immutable snapshot.
Future<WorkoutTemplate?> showProgramDayPlan(
  BuildContext context,
  WorkoutAccess access,
) => showDialog<WorkoutTemplate>(
  context: context,
  builder: (_) => _Guard(
    access: access,
    builder: (_) => _TemplateEditor(
      access: access,
      initial: null,
      create: true,
      inlineDay: true,
    ),
  ),
);

Future<void> copyWorkoutToTemplate(
  BuildContext context,
  WorkoutAccess? access,
  WorkoutSession source,
) async {
  late final WorkoutTemplate copy;
  try {
    copy = WorkoutTemplate.fromCompleted(
      id: newWorkoutId(),
      name: 'Kopija treninga',
      session: source,
    );
  } on FormatException {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Ovaj trening nije moguće kopirati kao predložak.'),
      ),
    );
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (_) => _Guard(
      access: access,
      builder: (_) =>
          _TemplateEditor(access: access, initial: copy, create: true),
    ),
  );
}

class _Guard extends ConsumerStatefulWidget {
  const _Guard({required this.access, required this.builder});
  final WorkoutAccess? access;
  final WidgetBuilder builder;
  @override
  ConsumerState<_Guard> createState() => _GuardState();
}

class _GuardState extends ConsumerState<_Guard> {
  bool _retired = false;
  @override
  Widget build(BuildContext context) {
    final current = ref.watch(workoutAccessProvider);
    final transition = ref.watch(accountTransitionProvider);
    _retired |=
        !identical(current, widget.access) ||
        (widget.access?.closed ?? false) ||
        transition != null;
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

class _TemplateList extends ConsumerStatefulWidget {
  const _TemplateList(this.access, {required this.canStart});
  final WorkoutAccess? access;
  final bool canStart;
  @override
  ConsumerState<_TemplateList> createState() => _TemplateListState();
}

class _TemplateListState extends ConsumerState<_TemplateList> {
  bool _busy = false;
  bool _archived = false;
  bool get _active =>
      mounted &&
      identical(ref.read(workoutAccessProvider), widget.access) &&
      !(widget.access?.closed ?? false) &&
      ref.read(accountTransitionProvider) == null;
  Future<void> _edit({
    WorkoutTemplate? template,
    bool duplicate = false,
  }) async {
    final initial = duplicate
        ? template!.copy(
            id: newWorkoutId(),
            name: template.name.length <= 111
                ? '${template.name} (kopija)'
                : template.name,
            archived: false,
          )
        : template;
    await showDialog<void>(
      context: context,
      builder: (_) => _Guard(
        access: widget.access,
        builder: (_) => _TemplateEditor(
          access: widget.access,
          initial: initial,
          create: template == null || duplicate,
        ),
      ),
    );
  }

  Future<void> _start(WorkoutTemplate template) async {
    if (!_active || _busy || !widget.canStart) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(templateStoreProvider(widget.access))
          .requireCurrent(template);
      if (mounted && _active) Navigator.pop(context, template);
    } catch (_) {
      if (mounted && _active) {
        ref.invalidate(templatesProvider(widget.access));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Predložak je promijenjen. Odaberi ponovno.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _archive(WorkoutTemplate template) async {
    if (!_active || _busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(templateStoreProvider(widget.access))
          .save(
            template.copy(archived: !template.archived),
            expected: template,
          );
      if (_active) ref.invalidate(templatesProvider(widget.access));
    } catch (_) {
      if (mounted && _active) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Predložak nije spremljen. Pokušaj ponovno.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final templates = ref.watch(templatesProvider(widget.access));
    final syncStore = ref.watch(templateStoreProvider(widget.access));
    final catalog = ref.watch(exerciseCatalogProvider);
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Predlošci treninga'),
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
                  const Text('Plan treninga nije zapis rezultata.'),
                  if (!widget.canStart)
                    const Text(
                      'Završi ili odustani od aktivnog treninga prije početka novog.',
                    ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _edit(),
                    icon: const Icon(Icons.add),
                    label: const Text('Novi predložak'),
                  ),
                  SwitchListTile(
                    title: const Text('Prikaži arhivirane'),
                    value: _archived,
                    onChanged: (value) => setState(() => _archived = value),
                  ),
                  templates.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (_, _) => TextButton(
                      onPressed: () =>
                          ref.invalidate(templatesProvider(widget.access)),
                      child: const Text('Pokušaj ponovno'),
                    ),
                    data: (items) => Column(
                      children: [
                        Text(planSyncLabel(syncStore.syncOutcome)),
                        if (syncStore.sync != null)
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => ref.invalidate(
                                    templatesProvider(widget.access),
                                  ),
                            child: const Text(
                              'Ponovno sinkroniziraj predloške',
                            ),
                          ),
                        if (items.where((t) => t.archived == _archived).isEmpty)
                          const Text('Nema predložaka.'),
                        for (final template in items.where(
                          (t) => t.archived == _archived,
                        ))
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    template.name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge,
                                  ),
                                  Text('${template.exercises.length} vježbi'),
                                  if (!template.archived &&
                                      !template.canStartWith(catalog))
                                    const Text(
                                      'Vježba nije dostupna. Uredi predložak ili provjeri katalog.',
                                    ),
                                  Wrap(
                                    spacing: 4,
                                    children: [
                                      if (!template.archived)
                                        FilledButton(
                                          onPressed:
                                              _busy ||
                                                  !widget.canStart ||
                                                  !template.canStartWith(
                                                    catalog,
                                                  )
                                              ? null
                                              : () => _start(template),
                                          child: const Text(
                                            'Započni iz predloška',
                                          ),
                                        ),
                                      TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _edit(template: template),
                                        child: const Text('Uredi predložak'),
                                      ),
                                      TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _edit(
                                                template: template,
                                                duplicate: true,
                                              ),
                                        child: const Text('Dupliciraj'),
                                      ),
                                      TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _archive(template),
                                        child: Text(
                                          template.archived
                                              ? 'Vrati'
                                              : 'Arhiviraj',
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

class _TemplateEditor extends ConsumerStatefulWidget {
  const _TemplateEditor({
    required this.access,
    required this.initial,
    required this.create,
    this.inlineDay = false,
  });
  final WorkoutAccess? access;
  final WorkoutTemplate? initial;
  final bool create;
  final bool inlineDay;
  @override
  ConsumerState<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends ConsumerState<_TemplateEditor> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _id = widget.initial?.id ?? newWorkoutId();
  late List<WorkoutExercise> _exercises = [...?widget.initial?.exercises];
  final _raw = <(String, String, SetField), String>{};
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _active =>
      mounted &&
      identical(ref.read(workoutAccessProvider), widget.access) &&
      !(widget.access?.closed ?? false) &&
      ref.read(accountTransitionProvider) == null;

  Future<void> _pick() async {
    final choices = await showExercisePicker(
      context,
      catalog: ref.read(exerciseCatalogProvider),
      selected: _exercises,
      routeGuard: (builder) => _Guard(access: widget.access, builder: builder),
    );
    if (!_active || choices == null) return;
    final ids = choices.map((e) => e.exerciseId).toSet();
    setState(() {
      final retained = _exercises.where((e) => ids.remove(e.exerciseId));
      _exercises = [
        ...retained,
        for (final e in choices.where((e) => ids.contains(e.exerciseId)))
          WorkoutExercise(
            exerciseId: e.exerciseId,
            exerciseName: e.exerciseName,
            sets: List.generate(4, (_) => WorkoutSet(id: newWorkoutId())),
          ),
      ];
      _raw.removeWhere(
        (key, _) => !_exercises.any((e) => e.exerciseId == key.$1),
      );
    });
  }

  void _replace(int index, List<WorkoutSet> sets) {
    final old = _exercises[index];
    setState(
      () => _exercises[index] = WorkoutExercise(
        exerciseId: old.exerciseId,
        exerciseName: old.exerciseName,
        sets: sets,
      ),
    );
  }

  void _move(int index, int delta) => setState(() {
    final item = _exercises.removeAt(index);
    _exercises.insert(index + delta, item);
  });

  String _fieldText(WorkoutExercise exercise, WorkoutSet set, SetField field) =>
      _raw[(exercise.exerciseId, set.id, field)] ??
      WorkoutDraft(WorkoutSession(id: 'planned', startedAt: DateTime.utc(2000)))
          .textFor(set, field);

  WorkoutSet _updated(WorkoutExercise exercise, WorkoutSet set) {
    final map = set.toMap();
    for (final field in SetField.values) {
      final key = (exercise.exerciseId, set.id, field);
      if (!_raw.containsKey(key)) continue;
      final measurement = parseMeasurement(field, _raw[key]!);
      if (!measurement.valid) {
        throw const FormatException('Invalid planned field');
      }
      map[field.key] = measurement.value;
    }
    return WorkoutSet.fromMap(map);
  }

  Future<void> _save(TemplateStore? store) async {
    if (!_active || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final next = WorkoutTemplate(
        id: _id,
        name: _name.text,
        archived: widget.initial?.archived ?? false,
        exercises: [
          for (final e in _exercises)
            WorkoutExercise(
              exerciseId: e.exerciseId,
              exerciseName: e.exerciseName,
              sets: [for (final set in e.sets) _updated(e, set)],
            ),
        ],
      );
      if (widget.inlineDay) {
        if (_active) Navigator.pop(context, next);
        return;
      }
      await store!.save(next, expected: widget.create ? null : widget.initial);
      if (!mounted || !_active) return;
      ref.invalidate(templatesProvider(widget.access));
      Navigator.pop(context);
    } catch (_) {
      if (_active) {
        setState(
          () => _error = 'Provjeri naziv, vježbe i planirane vrijednosti. Ako je predložak izmijenjen drugdje, otvori ga ponovno.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _label(SetField field) => switch (field) {
    SetField.weight => 'kg',
    SetField.repetitions => 'Pon.',
    SetField.duration => 'Trajanje (s)',
    SetField.distance => 'Udaljenost (m)',
    SetField.rest => 'Odmor (s)',
    SetField.speed => 'km/h',
    SetField.cadence => 'o/min',
    SetField.assistance => 'Pomoć (kg)',
    SetField.jumpHeight => 'Skok (cm)',
    SetField.boxHeight => 'Kutija (cm)',
  };

  @override
  Widget build(BuildContext context) {
    final store = widget.inlineDay
        ? null
        : ref.watch(templateStoreProvider(widget.access));
    final catalog = ref.watch(exerciseCatalogProvider);
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.inlineDay
                ? 'Novi dan treninga'
                : widget.create
                ? 'Novi predložak'
                : 'Uredi predložak',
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
                    onPressed:
                        _saving ||
                            _name.text.trim().isEmpty ||
                            _exercises.isEmpty
                        ? null
                        : () => _save(store),
                    child: Text(
                      widget.inlineDay ? 'Dodaj dan' : 'Spremi predložak',
                    ),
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
                key: const ValueKey('planned-editor-scroll'),
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'Planirane vrijednosti · neće se zapisati kao stvarni rezultat.',
                  ),
                  TextField(
                    controller: _name,
                    maxLength: 120,
                    decoration: InputDecoration(
                      labelText: widget.inlineDay
                          ? 'Naziv dana'
                          : 'Naziv predloška',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _pick,
                    icon: const Icon(Icons.add),
                    label: const Text('Odaberi vježbe'),
                  ),
                  for (final (index, exercise) in _exercises.indexed)
                    Card(
                      key: ValueKey(exercise.exerciseId),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    exercise.exerciseName,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Pomakni gore',
                                  onPressed: index == 0 || _saving
                                      ? null
                                      : () => _move(index, -1),
                                  icon: const Icon(Icons.arrow_upward),
                                ),
                                IconButton(
                                  tooltip: 'Pomakni dolje',
                                  onPressed:
                                      index == _exercises.length - 1 || _saving
                                      ? null
                                      : () => _move(index, 1),
                                  icon: const Icon(Icons.arrow_downward),
                                ),
                                IconButton(
                                  tooltip: 'Ukloni planiranu vježbu',
                                  onPressed: _saving
                                      ? null
                                      : () => setState(() {
                                          _exercises.removeAt(index);
                                          _raw.removeWhere(
                                            (key, _) =>
                                                key.$1 == exercise.exerciseId,
                                          );
                                        }),
                                  icon: const Icon(Icons.remove_circle_outline),
                                ),
                              ],
                            ),
                            for (final (i, set) in exercise.sets.indexed)
                              Padding(
                                key: ValueKey(set.id),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            'Planirana serija ${i + 1}',
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Ukloni seriju',
                                          onPressed:
                                              exercise.sets.length <= 1 ||
                                                  _saving
                                              ? null
                                              : () {
                                                  _raw.removeWhere(
                                                    (key, _) =>
                                                        key.$1 ==
                                                            exercise
                                                                .exerciseId &&
                                                        key.$2 == set.id,
                                                  );
                                                  _replace(
                                                    index,
                                                    exercise.sets
                                                        .where(
                                                          (s) => s.id != set.id,
                                                        )
                                                        .toList(),
                                                  );
                                                },
                                          icon: const Icon(
                                            Icons.remove_circle_outline,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        for (final field in {
                                          ...EditorProfile(
                                            catalog
                                                    .where(
                                                      (e) =>
                                                          e.id ==
                                                          exercise.exerciseId,
                                                    )
                                                    .firstOrNull
                                                    ?.measurementProfile ??
                                                MeasurementProfile.strength,
                                          ).fields,
                                          SetField.rest,
                                        })
                                          SizedBox(
                                            width: 132,
                                            child: TextFormField(
                                              key: ValueKey((set.id, field)),
                                              initialValue: _fieldText(
                                                exercise,
                                                set,
                                                field,
                                              ),
                                              keyboardType:
                                                  TextInputType.numberWithOptions(
                                                    decimal: !field.seconds,
                                                  ),
                                              decoration: InputDecoration(
                                                labelText: _label(field),
                                                border:
                                                    const OutlineInputBorder(),
                                              ),
                                              onChanged: (value) =>
                                                  _raw[(
                                                        exercise.exerciseId,
                                                        set.id,
                                                        field,
                                                      )] =
                                                      value,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            TextButton.icon(
                              onPressed: exercise.sets.length >= 100 || _saving
                                  ? null
                                  : () => _replace(index, [
                                      ...exercise.sets,
                                      WorkoutSet(id: newWorkoutId()),
                                    ]),
                              icon: const Icon(Icons.add),
                              label: const Text('Dodaj planiranu seriju'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_error != null)
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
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

class PlannedExerciseSummary extends StatelessWidget {
  const PlannedExerciseSummary({super.key, required this.exercise});
  final WorkoutExercise exercise;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Planirano · ${exercise.sets.length} serija',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        for (final (index, set) in exercise.sets.indexed)
          Text(
            '${index + 1}. ${[if (set.weightKg != null) '${formatMeasurement(set.weightKg!)} kg', if (set.repetitions != null) '${formatMeasurement(set.repetitions!)} pon.', ...additionalMeasurementLabels(set)].join(' · ')}',
          ),
      ],
    ),
  );
}
