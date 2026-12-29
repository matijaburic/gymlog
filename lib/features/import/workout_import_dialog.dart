import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../sync/account_controller.dart';
import '../sync/workout_sync.dart';
import '../workout/custom_catalog_service.dart';
import '../workout/custom_catalog_store.dart';
import '../workout/custom_exercise.dart';
import '../workout/exercise.dart';
import '../workout/exercise_catalog.dart';
import '../workout/storage/workout_store.dart';
import '../workout/workout_controller.dart';
import '../workout/workout_measurement_labels.dart';
import '../workout/workout_session.dart';
import 'workout_import_plan.dart';
import 'workout_notes.dart';

Future<void> showWorkoutImport(
  BuildContext context,
  WidgetRef ref,
  WorkoutAccess? access,
) async {
  final personal = ref.read(personalWorkoutAccessProvider);
  final store =
      access?.store ?? ref.read(scopedStoreFactoryProvider)('local-only');
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Dialog.fullscreen(
      child: _WorkoutImport(
        access: access,
        personal: personal,
        store: store,
        destination: access?.coaching?.name ?? 'Moji treninzi',
      ),
    ),
  );
}

class _WorkoutImport extends ConsumerStatefulWidget {
  const _WorkoutImport({
    required this.access,
    required this.personal,
    required this.store,
    required this.destination,
  });
  final WorkoutAccess? access;
  final WorkoutAccess? personal;
  final SyncWorkoutStore store;
  final String destination;
  @override
  ConsumerState<_WorkoutImport> createState() => _WorkoutImportState();
}

String _profileLabel(MeasurementProfile profile) => switch (profile) {
  MeasurementProfile.strength => 'Snaga (kg i ponavljanja)',
  MeasurementProfile.bodyweight => 'Vlastita težina',
  MeasurementProfile.cardio => 'Kardio (vrijeme)',
  MeasurementProfile.isometric => 'Izdržaj',
  MeasurementProfile.conditioning => 'Kondicijska vježba',
  MeasurementProfile.loadedCarry => 'Nošenje tereta',
  MeasurementProfile.plyometrics => 'Skokovi',
  MeasurementProfile.mobility => 'Mobilnost',
  MeasurementProfile.assessment => 'Testiranje',
};

String _setSummary(WorkoutSet set) => [
  if (set.weightKg != null) measurementLabel('Težina', set.weightKg, ' kg'),
  if (set.repetitions != null) measurementLabel('Ponavljanja', set.repetitions),
  ...additionalMeasurementLabels(set, includeResistanceMode: false),
].join(' · ');

String _problem(ImportProblem problem) => switch (problem) {
  ImportProblem.missingDate => 'Nedostaje datum treninga.',
  ImportProblem.invalidDate => 'Datum nije valjan.',
  ImportProblem.repeatedDate => 'Datum je naveden više puta. Provjeri popis.',
  ImportProblem.missingMeasurements => 'Nedostaju mjerenja.',
  ImportProblem.unknownExercise => 'Vježba nije pronađena u katalogu.',
  ImportProblem.ambiguousExercise => 'Više mogućih vježbi. Odaberi točnu.',
  ImportProblem.retiredExercise => 'Ovo nije vježba za unos treninga. Ukloni taj redak iz popisa, a mjerenja i testove unesi odvojeno.',
  ImportProblem.ambiguousComma =>
    'Nije jasno označava li zarez decimalu ili novu seriju.',
  ImportProblem.unsupportedMeasurements =>
    'Mjerenja nisu jednoznačna. Ispravi ih.',
  ImportProblem.tooManySets => 'Previše serija u jednom retku.',
};

class _WorkoutImportState extends ConsumerState<_WorkoutImport> {
  final _text = TextEditingController();
  final _name = TextEditingController();
  final _measurements = TextEditingController();
  ImportCommaMode _mode = ImportCommaMode.unconfirmed;
  List<ImportRow>? _rows;
  final _new = <String, Exercise>{};
  int? _editing;
  Exercise? _selected;
  bool _create = false;
  MeasurementProfile? _profile;
  MuscleGroup? _group;
  bool _confirming = false;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _text.dispose();
    _name.dispose();
    _measurements.dispose();
    super.dispose();
  }

  bool _active({bool watch = false}) {
    if (!mounted) return false;
    final access = watch
        ? ref.watch(workoutAccessProvider)
        : ref.read(workoutAccessProvider);
    final personal = watch
        ? ref.watch(personalWorkoutAccessProvider)
        : ref.read(personalWorkoutAccessProvider);
    final transition = watch
        ? ref.watch(accountTransitionProvider)
        : ref.read(accountTransitionProvider);
    return identical(access, widget.access) &&
        identical(personal, widget.personal) &&
        !(access?.closed ?? false) &&
        !(personal?.closed ?? false) &&
        transition == null &&
        (access != null || !ref.read(backendBootstrapProvider).configured);
  }

  void _check() {
    if (!_active()) throw const SyncCancelled();
  }

  bool _restored({bool watch = false}) {
    if (widget.access?.uid == null) return true;
    final sync =
        (watch ? ref.watch(syncViewProvider) : ref.read(syncViewProvider))
            .asData
            ?.value;
    return identical(sync?.access, widget.access) &&
        sync?.recovery == RecoveryStatus.restored;
  }

  List<Exercise> _entries() => {
    for (final entry in _new.values) entry.id: entry,
    for (final entry in ref.read(exerciseCatalogProvider)) entry.id: entry,
  }.values.toList();

  void _parse() {
    _check();
    try {
      final rows = parseWorkoutNotes(_text.text, _entries(), commaMode: _mode);
      setState(() {
        _rows = rows;
        _message = rows.isEmpty ? 'Nema treninga za pregled.' : null;
      });
    } catch (_) {
      setState(
        () => _message = 'Popis nije moguće obraditi. Podijeli dugi popis na manje dijelove.',
      );
    }
  }

  void _edit(int index) {
    final row = _rows![index];
    if (row.date == null ||
        row.name.isEmpty ||
        row.problem == ImportProblem.retiredExercise) {
      return;
    }
    setState(() {
      _editing = index;
      _selected = row.exercise?.selectable == true ? row.exercise : null;
      _create = false;
      _name.text = row.name;
      _measurements.text = row.measurementText;
      _profile = null;
      _group = null;
      _message = null;
    });
  }

  void _apply() {
    _check();
    final index = _editing!;
    final row = _rows![index];
    try {
      final Exercise selected;
      if (_create) {
        if (_profile == null || _group == null) {
          throw const FormatException('Missing type');
        }
        final proposed = newCustomExercise(
          _name.text.trim(),
          _profile!,
          _group!,
        );
        final duplicate = _entries()
            .where(
              (entry) =>
                  normalizeExerciseName(entry.name) ==
                  normalizeExerciseName(proposed.name),
            )
            .firstOrNull;
        if (duplicate != null && duplicate.id != proposed.id) {
          throw const CustomExerciseConflict();
        }
        selected = duplicate ?? proposed;
      } else {
        if (_selected == null) throw const FormatException('Missing exercise');
        selected = _selected!;
      }
      final updated = row.resolve(
        selected,
        _mode,
        correctedMeasurements: _measurements.text,
      );
      if (!updated.ready) {
        setState(() => _message = _problem(updated.problem!));
        return;
      }
      setState(() {
        if (_create && !_entries().any((entry) => entry.id == selected.id)) {
          _new[selected.id] = selected;
        }
        final rows = [..._rows!];
        rows[index] = updated;
        // Reuse explicitly chosen mapping for other unresolved matching names.
        for (var i = 0; i < rows.length; i++) {
          final other = rows[i];
          if (i != index &&
              !other.ready &&
              other.date != null &&
              normalizeExerciseName(other.name) ==
                  normalizeExerciseName(row.name)) {
            rows[i] = other.resolve(selected, _mode);
          }
        }
        _rows = rows;
        _editing = null;
        _message = null;
      });
    } catch (_) {
      setState(
        () => _message =
            'Provjeri naziv, postojeću vježbu, vrstu i mišićnu skupinu.',
      );
    }
  }

  Future<void> _save() async {
    if (_busy || !_active() || !_restored() || !_confirming) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    var catalogTouched = false;
    var finished = false;
    try {
      _check();
      final rows = [..._rows!];
      final provisional = WorkoutImportPlan.fromRows(rows);
      // Reject conflicts before any new definitions are created.
      await validateWorkoutImport(widget.store, provisional, check: _check);
      _check();
      final service = ref.read(customCatalogServiceProvider(widget.personal));
      final confirmed = <String, Exercise>{};
      for (final exercise in _new.values.where(
        (e) => rows.any((r) => r.exercise?.id == e.id),
      )) {
        _check();
        catalogTouched = true;
        confirmed[exercise.id] = await service.add(exercise);
        _check();
      }
      final resolved = [
        for (final row in rows)
          if (confirmed.containsKey(row.exercise?.id))
            row.resolve(confirmed[row.exercise!.id]!, _mode)
          else
            row,
      ];
      final plan = WorkoutImportPlan.fromRows(resolved);
      _check();
      if (!_restored()) throw const SyncCancelled();
      final count = await persistWorkoutImport(
        widget.store,
        plan,
        sync: widget.access?.uid != null,
        check: _check,
      );
      if (!mounted || !_active()) return;
      if (catalogTouched) {
        ref.invalidate(customCatalogSnapshotProvider(widget.personal));
      }
      finished = true;
      ref.invalidate(workoutHistoryProvider);
      ref.invalidate(workoutReferenceHistoryProvider(widget.access));
      if (widget.access?.uid != null) {
        unawaited(ref.read(workoutSyncProvider)?.request());
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            count == 0
                ? 'Ti su treninzi već uvezeni.'
                : 'Uvezeni treninzi: $count.',
          ),
        ),
      );
      Navigator.of(context).pop();
    } on WorkoutImportConflict catch (error) {
      if (_active()) {
        setState(
          () => _message =
              'Postojeći ili obrisani trening na datum: ${error.conflicts.keys.join(', ')}. Ništa nije prepisano. Ispravi popis.',
        );
      }
    } on StaleWorkout {
      if (_active()) {
        setState(() {
          _confirming = false;
          _message = 'Povijest treninga promijenila se ili čeka sinkronizaciju. Provjeri stanje i ponovno potvrdi uvoz. Ništa nije prepisano.';
        });
      }
    } catch (_) {
      if (_active()) {
        setState(
          () => _message = 'Uvoz nije potvrđen. Provjeri pristup, mjerenja i postojeće vježbe. Ako je nova vježba spremljena, ponovni pokušaj će je prepoznati.',
        );
      }
    } finally {
      if (_active()) {
        if (catalogTouched && !finished) {
          ref.invalidate(customCatalogSnapshotProvider(widget.personal));
        }
        setState(() => _busy = false);
      }
    }
  }

  Widget _body(CustomCatalogSnapshot? catalog) {
    final rows = _rows;
    final index = _editing;
    final canCreate = catalog?.canCreate ?? false;
    if (index != null) {
      final row = rows![index];
      final entries = _entries().where((e) => e.selectable).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Ispravi redak ${row.line}'),
          Text(row.source),
          const SizedBox(height: 8),
          if (canCreate)
            SwitchListTile(
              title: const Text('Dodaj novu vježbu'),
              value: _create,
              onChanged: (value) => setState(() => _create = value),
            ),
          if (_create) ...[
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Naziv nove vježbe'),
            ),
            DropdownButtonFormField<MeasurementProfile>(
              key: const ValueKey('import-measurement-profile'),
              initialValue: _profile,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Vrsta mjerenja'),
              items: [
                for (final p in MeasurementProfile.values.where(
                  (p) => p != MeasurementProfile.assessment,
                ))
                  DropdownMenuItem(value: p, child: Text(_profileLabel(p))),
              ],
              onChanged: (value) => setState(() => _profile = value),
            ),
            DropdownButtonFormField<MuscleGroup>(
              key: const ValueKey('import-muscle-group'),
              initialValue: _group,
              decoration: const InputDecoration(labelText: 'Mišićna skupina'),
              items: [
                for (final g in MuscleGroup.values)
                  DropdownMenuItem(value: g, child: Text(g.label)),
              ],
              onChanged: (value) => setState(() => _group = value),
            ),
          ] else ...[
            DropdownButtonFormField<String>(
              initialValue: entries.any((e) => e.id == _selected?.id)
                  ? _selected?.id
                  : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Postojeća vježba'),
              items: [
                for (final e in entries)
                  DropdownMenuItem(value: e.id, child: Text(e.name)),
              ],
              onChanged: (id) => setState(
                () => _selected = entries.where((e) => e.id == id).firstOrNull,
              ),
            ),
            if (!canCreate)
              const Text(
                'Za novu vježbu na prijavljenom računu potrebna je potvrda poslužitelja.',
              ),
          ],
          const SizedBox(height: 8),
          TextField(
            controller: _measurements,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Mjerenja po serijama',
            ),
          ),
          const Text(
            'Primjer: kg=40 reps=8; kg=45 reps=7,5 ili s=30 kmh=12 rpm=45 rest=20. Točka-zarez odvaja serije. Dodatno: m, assist, band, box, jump, bells, side, position.',
          ),
          FilledButton(
            onPressed: _apply,
            child: const Text('Primijeni ispravak'),
          ),
          TextButton(
            onPressed: () => setState(() {
              _editing = null;
              _message = null;
            }),
            child: const Text('Odustani od ispravka'),
          ),
        ],
      );
    }
    if (rows == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Zalijepi datirane zapise treninga. Podaci se obrađuju na uređaju.',
          ),
          TextField(
            controller: _text,
            minLines: 6,
            maxLines: 12,
            decoration: const InputDecoration(
              labelText: 'Popis treninga',
              hintText: '14.10.2020.\nBench press 40x8,7,6\nAir bike 3x30 s',
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<ImportCommaMode>(
            key: const ValueKey('import-comma-mode'),
            initialValue: _mode,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Zarez u ponavljanjima',
            ),
            items: const [
              DropdownMenuItem(
                value: ImportCommaMode.unconfirmed,
                child: Text('Provjeri nejasne zapise'),
              ),
              DropdownMenuItem(
                value: ImportCommaMode.setSeparator,
                child: Text('Zarez odvaja serije'),
              ),
              DropdownMenuItem(
                value: ImportCommaMode.decimalSeparator,
                child: Text('Zarez je decimalni znak'),
              ),
            ],
            onChanged: (value) =>
                setState(() => _mode = value ?? ImportCommaMode.unconfirmed),
          ),
          FilledButton(
            onPressed: _parse,
            child: const Text('Pripremi pregled'),
          ),
        ],
      );
    }
    final ready = rows.isNotEmpty && rows.every((row) => row.ready);
    final dates = rows
        .where((row) => row.date != null)
        .map((row) => row.date)
        .toSet();
    final newCount = _new.values
        .where((e) => rows.any((r) => r.exercise?.id == e.id))
        .length;
    if (_confirming) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Potvrdi uvoz: ${dates.length} treninga za ${widget.destination}.',
          ),
          if (newCount > 0) Text('Nove vježbe u katalogu: $newCount.'),
          const Text('Postojeći se treninzi neće prepisati.'),
          FilledButton(
            onPressed: !_busy && ready && _restored(watch: true) ? _save : null,
            child: Text(_busy ? 'Sprema se…' : 'Potvrdi uvoz'),
          ),
          TextButton(
            onPressed: _busy ? null : () => setState(() => _confirming = false),
            child: const Text('Natrag na pregled'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Pregled: ${dates.length} treninga · ${rows.length} redaka'),
        if (!ready)
          Text('Redaka za ispravak: ${rows.where((r) => !r.ready).length}'),
        if (ready)
          ExpansionTile(
            title: const Text('CSV pregled'),
            children: [
              SelectableText(workoutNotesCsv(rows)),
              TextButton(
                onPressed: () async {
                  _check();
                  await Clipboard.setData(
                    ClipboardData(text: workoutNotesCsv(rows)),
                  );
                },
                child: const Text('Kopiraj CSV'),
              ),
            ],
          ),
        if (!_restored(watch: true))
          const Text('Prvo pričekaj obnovu povijesti treninga.'),
        FilledButton(
          onPressed: ready && _restored(watch: true)
              ? () => setState(() {
                  _confirming = true;
                  _message = null;
                })
              : null,
          child: const Text('Nastavi na potvrdu'),
        ),
        TextButton(
          onPressed: () => setState(() {
            _rows = null;
            _new.clear();
            _message = null;
          }),
          child: const Text('Uredi zalijepljeni tekst'),
        ),
        for (final (i, row) in rows.indexed)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (row.date != null)
                    Text(
                      MaterialLocalizations.of(context)
                          .formatCompactDate(row.date!),
                    ),
                  Text(row.source),
                  if (row.ready) ...[
                    Text(
                      row.exercise!.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    for (final (n, set) in row.sets.indexed)
                      Text('${n + 1}. ${_setSummary(set)}'),
                  ] else
                    Text(
                      _problem(row.problem!),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  if (row.date != null &&
                      row.name.isNotEmpty &&
                      row.problem != ImportProblem.retiredExercise)
                    TextButton(
                      onPressed: () => _edit(i),
                      child: const Text('Ispravi / odaberi vježbu'),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = _active(watch: true);
    if (!active) {
      return Scaffold(
        appBar: AppBar(title: const Text('Uvoz nije dostupan')),
        body: Center(
          child: TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Zatvori'),
          ),
        ),
      );
    }
    final catalog = ref
        .watch(customCatalogSnapshotProvider(widget.personal))
        .asData
        ?.value;
    // Keep service alive while the active dialog is committing.
    ref.watch(customCatalogServiceProvider(widget.personal));
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Uvezi treninge'),
          automaticallyImplyLeading: false,
          actions: [
            IconButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              tooltip: 'Zatvori',
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 700),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Odredište: ${widget.destination}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    if (_message != null)
                      Text(
                        _message!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    _body(catalog),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
