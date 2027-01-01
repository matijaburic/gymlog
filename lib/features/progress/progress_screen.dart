import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/destination.dart';
import '../../shared/empty_panel.dart';
import '../profile/account_status.dart';
import '../health/health_panel.dart';
import '../health/health_record.dart';
import '../sync/account_controller.dart';
import '../sync/workout_sync.dart';
import '../workout/exercise.dart';
import '../workout/custom_exercise.dart';
import '../trainer/personal_workout_sharing.dart';
import '../trainer/personal_workout_share_dialog.dart';
import '../workout/exercise_catalog.dart';
import '../workout/storage/workout_store.dart';
import '../workout/workout_controller.dart';
import '../workout/workout_draft.dart';
import '../workout/workout_session.dart';
import 'exercise_progress.dart';
import 'modality_progress.dart';
import 'progress_chart.dart';
import 'progress_set_details.dart';

class ProgressScreen extends ConsumerWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountProvider);
    final access = ref.watch(workoutAccessProvider);
    if (ref.watch(accountTransitionProvider) != null ||
        (access?.closed ?? false)) {
      return const Center(
        child: CircularProgressIndicator(
          semanticsLabel: 'Promjena računa u tijeku',
        ),
      );
    }
    if (access == null && ref.watch(backendBootstrapProvider).configured) {
      return WorkoutAccountGate(status: account.status);
    }
    return _ScopedProgress(key: ObjectKey(access), access: access);
  }
}

/// The selection belongs to this access activation, not to the app or UID.
/// A new activation discards it and the entire previous history presentation.
class _ScopedProgress extends ConsumerStatefulWidget {
  const _ScopedProgress({super.key, required this.access});

  final WorkoutAccess? access;

  @override
  ConsumerState<_ScopedProgress> createState() => _ScopedProgressState();
}

class _ScopedProgressState extends ConsumerState<_ScopedProgress> {
  String? _selectedId;
  ProgressVariant? _selectedVariant;
  CarryVariant? _selectedCarry;
  HealthKind? _healthKind;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          identical(ref.read(workoutAccessProvider), widget.access)) {
        unawaited(
          ref
              .read(workoutSyncProvider)
              ?.request(reconcile: true, historyEntry: true),
        );
      }
    });
  }

  Future<void> _pick() async {
    final access = widget.access;
    final result = await showDialog<Exercise>(
      context: context,
      builder: (_) => _ScopedProgressPickerDialog(access: access),
    );
    if (!mounted || result == null || (widget.access?.closed ?? false)) return;
    if (!identical(ref.read(workoutAccessProvider), widget.access)) return;
    setState(() {
      if (_selectedId != result.id) {
        _selectedVariant = null;
        _selectedCarry = null;
      }
      _selectedId = result.id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final access = widget.access;
    final coachShares = access != null && access.coaching != null
        ? ref.watch(sharedPersonalHistoryProvider(access))
        : null;
    final sharedRows = coachShares?.isLoading == true
        ? const <SharedPersonalWorkout>[]
        : coachShares?.asData?.value ?? const <SharedPersonalWorkout>[];
    final baseCatalog = ref.watch(exerciseCatalogProvider);
    final catalog = _progressCatalog(baseCatalog, sharedRows);
    final selected = catalog
        .where((value) => value.id == _selectedId)
        .firstOrNull;
    final liveSync = ref.watch(syncViewProvider).asData?.value;
    final sync = access?.uid == null
        ? null
        : identical(access, liveSync?.access)
        ? liveSync
        : const SyncView();
    final conflicts = {
      for (final record
          in sync?.records.entries ??
              const <MapEntry<String, WorkoutSyncState>>[])
        if (record.value.conflicting) record.key,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            ChoiceChip(
              label: const Text('Vježbe'),
              selected: _healthKind == null,
              onSelected: (_) => setState(() => _healthKind = null),
            ),
            ChoiceChip(
              label: const Text('Mjerenja'),
              selected: _healthKind == HealthKind.body,
              onSelected: (_) => setState(() => _healthKind = HealthKind.body),
            ),
            ChoiceChip(
              label: const Text('Testovi'),
              selected: _healthKind == HealthKind.fitness,
              onSelected: (_) =>
                  setState(() => _healthKind = HealthKind.fitness),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_healthKind case final kind?)
          HealthPanel(key: ValueKey(kind), access: access, kind: kind)
        else ...[
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 52),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
            onPressed: _pick,
            child: Row(
              children: [
                const Icon(Icons.search),
                const SizedBox(width: 12),
                Expanded(child: Text(selected?.name ?? 'Odaberi vježbu')),
                const Icon(Icons.expand_more),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (sync != null && sync.recovery != RecoveryStatus.restored) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                '${recoveryLabel(sync.recovery)!}. '
                'Napredak možda nije potpun.',
              ),
            ),
            if (sync.recovery == RecoveryStatus.incomplete)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => ref
                      .read(workoutSyncProvider)
                      ?.request(reconcile: true, deliberate: true),
                  child: const Text('Pokušaj ponovno'),
                ),
              ),
            const SizedBox(height: 12),
          ],
          if (coachShares != null) ...[
            if (coachShares.isLoading) const LinearProgressIndicator(),
            if (coachShares.hasError)
              const Text(
                'Podijeljeni treninzi nisu dostupni. Napredak možda nije potpun.',
              ),
            TextButton(
              onPressed: () =>
                  ref.invalidate(sharedPersonalHistoryProvider(access!)),
              child: const Text('Osvježi podijeljene treninge'),
            ),
          ],
          if (conflicts.isNotEmpty) ...[
            const Text('Treninzi sa sukobom zapisa nisu uključeni u napredak.'),
            const SizedBox(height: 12),
          ],
          ref
              .watch(workoutHistoryProvider)
              .when(
                skipLoadingOnRefresh: false,
                skipLoadingOnReload: false,
                loading: () => const Center(
                  child: CircularProgressIndicator(
                    semanticsLabel: 'Učitavanje napretka',
                  ),
                ),
                error: (error, _) => Column(
                  children: [
                    EmptyPanel(
                      icon: Icons.error_outline,
                      title: 'Napredak nije dostupan',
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
                  if (selected == null) {
                    return EmptyPanel(
                      icon: Destination.progress.icon,
                      title: sessions.isEmpty && sharedRows.isEmpty
                          ? 'Još nema podataka'
                          : 'Odaberi vježbu za napredak',
                      message: 'Odaberi vježbu za pregled zapisanih rezultata.',
                    );
                  }
                  // Until synchronization reads a row's status, we cannot
                  // distinguish that row from a stored unresolved conflict.
                  final ownEligible = sync == null
                      ? sessions
                      : sessions
                            .where(
                              (session) => sync.records.containsKey(session.id),
                            )
                            .toList();
                  final eligibleSessions = combineSharedPersonalHistory(
                    ownEligible,
                    sharedRows,
                  );
                  final waitingForStatus = ownEligible.length < sessions.length;
                  if (metricsFor(selected.measurementProfile).isNotEmpty) {
                    final modality = calculateModalityProgress(
                      eligibleSessions,
                      selected.id,
                      selected.measurementProfile,
                      excludedSessionIds: conflicts,
                      selectedCarry: _selectedCarry,
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (waitingForStatus)
                          const Text(
                            'Čeka provjeru stanja nekih treninga. Napredak možda nije potpun.',
                          ),
                        if (modality.points.isEmpty)
                          const EmptyPanel(
                            icon: Icons.insights,
                            title: 'Još nema podataka',
                            message: 'Nema završenih treninga s tom vježbom.',
                          )
                        else ...[
                          if (modality.carries.length > 1)
                            DropdownButton<CarryVariant>(
                              isExpanded: true,
                              itemHeight: null,
                              value: modality.selectedCarry,
                              items: [
                                for (final variant in modality.carries)
                                  DropdownMenuItem(
                                    value: variant,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      child: Text(carryVariantLabel(variant)),
                                    ),
                                  ),
                              ],
                              onChanged: (value) =>
                                  setState(() => _selectedCarry = value),
                            )
                          else if (modality.selectedCarry case final carry?)
                            Text(carryVariantLabel(carry)),
                          ModalityProgressResults(
                            key: ValueKey((
                              selected.id,
                              modality.selectedCarry,
                            )),
                            progress: modality,
                          ),
                        ],
                      ],
                    );
                  }
                  final progress = calculateExerciseProgress(
                    eligibleSessions,
                    selected.id,
                    excludedSessionIds: conflicts,
                    selectedVariant: _selectedVariant,
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (waitingForStatus) ...[
                        const Text(
                          'Čeka provjeru stanja nekih treninga. '
                          'Napredak možda nije potpun.',
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (progress.points.isEmpty)
                        EmptyPanel(
                          icon: Destination.progress.icon,
                          title: 'Još nema podataka',
                          message: waitingForStatus
                              ? 'Rezultati će se prikazati nakon provjere stanja zapisa.'
                              : 'Nema završenih treninga s tom vježbom.',
                        )
                      else ...[
                        if (progress.variants.length > 1)
                          DropdownButton<ProgressVariant>(
                            isExpanded: true,
                            itemHeight: null,
                            value: progress.variant,
                            items: [
                              for (final variant in progress.variants)
                                DropdownMenuItem(
                                  value: variant,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    child: Text(progressVariantLabel(variant)),
                                  ),
                                ),
                            ],
                            onChanged: (value) =>
                                setState(() => _selectedVariant = value),
                          )
                        else
                          Text(progressVariantLabel(progress.variant)),
                        const SizedBox(height: 12),
                        ExerciseProgressResults(
                          key: ValueKey((selected.id, progress.variant)),
                          progress: progress,
                        ),
                      ],
                    ],
                  );
                },
              ),
        ],
      ],
    );
  }
}

/// Retire an open foreign-history picker on background or account change.
/// Its catalog follows current authorization rather than a captured list.
class _ScopedProgressPickerDialog extends ConsumerStatefulWidget {
  const _ScopedProgressPickerDialog({required this.access});
  final WorkoutAccess? access;
  @override
  ConsumerState<_ScopedProgressPickerDialog> createState() =>
      _ScopedProgressPickerDialogState();
}

class _ScopedProgressPickerDialogState
    extends ConsumerState<_ScopedProgressPickerDialog>
    with WidgetsBindingObserver {
  bool _retired = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed &&
        mounted &&
        widget.access?.coaching != null) {
      setState(() => _retired = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = widget.access;
    final current =
        identical(ref.watch(workoutAccessProvider), access) &&
        ref.watch(accountTransitionProvider) == null &&
        !(access?.closed ?? false);
    if (!current || _retired) {
      return AlertDialog(
        content: const Text('Odabir vježbe trenutno nije dostupan.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Zatvori'),
          ),
        ],
      );
    }
    final shared = access != null && access.coaching != null
        ? ref.watch(sharedPersonalHistoryProvider(access))
        : null;
    final base = ref.watch(exerciseCatalogProvider);
    final sharedRows = shared?.isLoading == true
        ? const <SharedPersonalWorkout>[]
        : shared?.asData?.value ?? const <SharedPersonalWorkout>[];
    final picker = _ProgressExercisePicker(
      catalog: _progressCatalog(base, sharedRows),
    );
    if (MediaQuery.sizeOf(context).width < 640) {
      return Dialog.fullscreen(child: picker);
    }
    return Dialog(
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
      child: picker,
    );
  }
}

List<Exercise> _progressCatalog(
  List<Exercise> base,
  List<SharedPersonalWorkout> sharedRows,
) => {
  for (final exercise in base) exercise.id: exercise,
  for (final exercise in customExercisesInHistory(
    sharedRows.map((row) => row.session),
  ))
    exercise.id: exercise,
}.values.toList();

class _ProgressExercisePicker extends StatefulWidget {
  const _ProgressExercisePicker({required this.catalog});

  final List<Exercise> catalog;

  @override
  State<_ProgressExercisePicker> createState() =>
      _ProgressExercisePickerState();
}

class _ProgressExercisePickerState extends State<_ProgressExercisePicker> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final results = findExercises(widget.catalog, query: _search.text);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Odaberi vježbu',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Zatvori odabir',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Pretraži vježbe',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Očisti pretragu',
                        onPressed: () => setState(_search.clear),
                        icon: const Icon(Icons.clear),
                      ),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: results.isEmpty
                  ? const Center(child: Text('Nema vježbi za ovaj odabir.'))
                  : ListView.builder(
                      key: ValueKey(_search.text),
                      itemCount: results.length,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemBuilder: (context, index) {
                        final exercise = results[index];
                        return ListTile(
                          key: ValueKey(exercise.id),
                          title: Text(exercise.name),
                          subtitle: Text(
                            '${exercise.muscleGroup.label} · ${exercise.type.label}',
                          ),
                          onTap: () => Navigator.of(context).pop(exercise),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

String progressVariantLabel(ProgressVariant variant) {
  final mode = switch (variant.mode) {
    ResistanceMode.externalWeight => 'Vanjska težina',
    ResistanceMode.bodyweight => 'Vlastita težina',
    ResistanceMode.assisted => 'Asistirano',
    ResistanceMode.band => 'Elastična traka',
    null => 'Nepoznat otpor',
  };
  return [
    mode,
    if (variant.assistanceKg != null)
      'pomoć ${formatMeasurement(variant.assistanceKg!)} kg'
    else if (variant.mode == ResistanceMode.assisted)
      'pomoć nije zapisana',
    if (variant.band != null)
      variant.band!
    else if (variant.mode == ResistanceMode.band)
      'vrsta nije zapisana',
    if (variant.recordedWeight != null)
      'zapisano ${formatMeasurement(variant.recordedWeight!)} kg',
    if (!variant.comparable) 'bez usporedbe',
  ].join(' · ');
}

String _resultLabel(ExerciseProgressPoint? point, ProgressVariant variant) {
  if (point == null) return '—';
  if (!point.hasVariant) return 'Varijanta nije zabilježena';
  if (!variant.comparable &&
      point.uncomparedRepetitions.length > 1 &&
      point.uncomparedRepetitions.any((value) => value != null)) {
    return '${point.uncomparedRepetitions.map((value) => value == null ? '—' : formatMeasurement(value)).join(' / ')} pon. po serijama';
  }
  final weight = point.weightKg;
  final repetitions = point.repetitions;
  if (weight == null && repetitions == null) {
    return variant.comparable ? 'Nema mjerenja' : 'Nema jednoznačnog rezultata';
  }
  if (weight == null) {
    return variant == externalProgressVariant
        ? '${formatMeasurement(repetitions!)} pon. · težina nije zapisana'
        : '${formatMeasurement(repetitions!)} pon.';
  }
  return '${formatMeasurement(weight)} kg · ${repetitions == null ? '—' : formatMeasurement(repetitions)} pon.';
}

/// The comparison uses the same descriptive total as the repetitions chart.
/// Personal records and the best-set labels retain their original semantics.
String _comparisonResultLabel(
  ExerciseProgressPoint? point,
  ProgressVariant variant,
) {
  if (point == null) return '—';
  final total = point.totalRepetitionsLabel ?? '—';
  final weight = point.weightKg;
  return [
    if (weight != null) '${formatMeasurement(weight)} kg',
    '$total pon. ukupno${point.totalRepetitionsPartial ? ' (djelomično)' : ''}',
    if (!point.hasVariant)
      'Varijanta nije zabilježena'
    else if (variant == externalProgressVariant && weight == null)
      'težina nije zapisana',
  ].join(' · ');
}

String _signedMeasurement(double? value, String unit) {
  if (value == null) return '—';
  final rounded = double.parse(value.toStringAsFixed(3));
  if (rounded == 0 && value != 0) {
    return value > 0 ? '< +0,001$unit' : '> −0,001$unit';
  }
  return '${rounded > 0 ? '+' : ''}${formatMeasurement(rounded)}$unit';
}

class ExerciseProgressResults extends StatelessWidget {
  const ExerciseProgressResults({super.key, required this.progress});

  final ExerciseProgress progress;

  @override
  Widget build(BuildContext context) {
    final locale = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    String date(DateTime value) => locale.formatCompactDate(value.toLocal());
    final variant = progress.variant;
    final external = variant == externalProgressVariant;
    final record = progress.weightRecord;
    final repRecord = progress.repRecord;
    final current = progress.current;
    final previous = progress.previous;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StatsCard(
          title: variant.comparable ? 'Usporedba treninga' : 'Zapisi treninga',
          entries: [
            (
              'Prethodni rezultat',
              _comparisonResultLabel(previous, variant),
              previous == null ? null : date(previous.completedAt),
            ),
            (
              'Trenutačni rezultat',
              _comparisonResultLabel(current, variant),
              current == null ? null : date(current.completedAt),
            ),
            if (external)
              (
                'Promjena težine',
                _signedMeasurement(progress.weightChangeKg, ' kg'),
                null,
              ),
            if (external)
              (
                'Promjena (%)',
                _signedMeasurement(progress.weightChangePercent, '%'),
                null,
              ),
          ],
          footer: !variant.comparable
              ? 'Ponavljanja su zbroj svih zapisanih serija vježbe. '
                    'Otpor nije dovoljno određen za usporedbu.'
              : 'Zadnja dva završena treninga s ovom vježbom. '
                    'Ponavljanja su zbroj svih zapisanih serija; težina i promjena '
                    'odnose se na odabranu varijantu. Praznine se ne preskaču.'
                    '${external ? ' Postotak se računa samo uz pozitivnu prethodnu težinu.' : ''}',
        ),
        const SizedBox(height: 12),
        if (variant.comparable)
          _StatsCard(
            title: 'Osobni rekordi',
            entries: [
              if (external)
                (
                  'Najveća težina',
                  _resultLabel(record, variant),
                  record == null ? null : date(record.completedAt),
                ),
              (
                'Najviše ponavljanja',
                repRecord == null
                    ? '—'
                    : '${formatMeasurement(repRecord.repetitions)} pon.',
                repRecord == null
                    ? null
                    : '${date(repRecord.completedAt)} · ${repRecord.weightKg == null ? progressVariantLabel(variant) : '${formatMeasurement(repRecord.weightKg!)} kg'}',
              ),
            ],
            footer: 'Stvarno zapisane serije samo za odabranu varijantu, bez procijenjenih maksimuma.',
          ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final weight = ProgressChart(
              points: progress.points,
              repetitions: false,
            );
            final reps = ProgressChart(
              points: progress.points,
              repetitions: true,
              comparable: variant.comparable,
            );
            if (!external) return reps;
            return constraints.maxWidth >= 700
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: weight),
                      const SizedBox(width: 12),
                      Expanded(child: reps),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [weight, const SizedBox(height: 12), reps],
                  );
          },
        ),
        const SizedBox(height: 20),
        Semantics(
          header: true,
          child: Text(
            'Rezultati po treningu',
            style: theme.textTheme.titleLarge,
          ),
        ),
        const SizedBox(height: 8),
        for (final point in progress.points.reversed)
          Card(
            color: theme.colorScheme.surfaceContainer,
            margin: const EdgeInsets.only(bottom: 8),
            child: ExpansionTile(
              key: ValueKey(point.sessionId),
              title: Text(_resultLabel(point, variant)),
              subtitle: Text(
                '${locale.formatFullDate(point.completedAt.toLocal())} · '
                'Ukupno: ${point.totalRepetitionsLabel ?? '—'} pon.${point.totalRepetitionsPartial ? ' (djelomično)' : ''}',
              ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              children: [ProgressSetDetails(point: point)],
            ),
          ),
      ],
    );
  }
}

class ModalityProgressResults extends StatelessWidget {
  const ModalityProgressResults({super.key, required this.progress});
  final ModalityProgress progress;

  @override
  Widget build(BuildContext context) {
    final points = progress.points;
    final profile = progress.profile;
    final metrics = metricsFor(profile);
    final locale = MaterialLocalizations.of(context);
    String date(DateTime value) => locale.formatCompactDate(value.toLocal());
    String reading(ExerciseProgressPoint? point, ProgressMetric metric) =>
        point?.metrics[metric]?.withUnit(metric.unit) ?? '—';
    String summary(ExerciseProgressPoint? point) => point == null
        ? '—'
        : [
            for (final metric in metrics)
              if (point.metrics.containsKey(metric))
                '${metric.label}: ${reading(point, metric)}',
          ].join(' · ');
    final current = points.lastOrNull;
    final previous = points.length > 1 ? points[points.length - 2] : null;
    final carryRecord = progress.carryRecord;
    final longest = profile == MeasurementProfile.isometric
        ? progress.record(ProgressMetric.longestSet)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        _StatsCard(
          title: 'Usporedba treninga',
          entries: [
            (
              'Prethodni rezultat',
              previous == null
                  ? '—'
                  : (summary(previous).isEmpty
                        ? 'Nema mjerenja'
                        : summary(previous)),
              previous == null ? null : date(previous.completedAt),
            ),
            (
              'Trenutačni rezultat',
              current == null
                  ? '—'
                  : (summary(current).isEmpty
                        ? 'Nema mjerenja'
                        : summary(current)),
              current == null ? null : date(current.completedAt),
            ),
          ],
          footer: profile == MeasurementProfile.loadedCarry
              ? 'Samo odabrana konfiguracija nošenja. Nepoznate konfiguracije nisu usporedivi rekordi.'
              : 'Samo stvarno zapisana mjerenja. Odmor nije aktivno trajanje; djelomični zbrojevi nisu potpuni rezultati.',
        ),
        if (carryRecord != null || longest != null) ...[
          const SizedBox(height: 12),
          _StatsCard(
            title: 'Osobni rekordi',
            entries: [
              if (carryRecord != null)
                (
                  'Najveća ukupna nošena težina',
                  reading(carryRecord, ProgressMetric.carryWeight),
                  date(carryRecord.completedAt),
                ),
              if (longest != null)
                (
                  'Najdulja serija',
                  reading(longest, ProgressMetric.longestSet),
                  date(longest.completedAt),
                ),
            ],
            footer: 'Stvarna zapisana mjerenja; trajanje i težina ne procjenjuju se jedno iz drugog.',
          ),
        ],
        for (final metric in metrics) ...[
          const SizedBox(height: 12),
          ProgressChart(
            key: ValueKey(metric),
            points: points,
            repetitions: metric == ProgressMetric.totalReps,
            metric: metric,
            profile: profile,
            comparable:
                profile != MeasurementProfile.loadedCarry ||
                (progress.selectedCarry != null &&
                    comparableCarry(progress.selectedCarry!)),
          ),
        ],
        const SizedBox(height: 20),
        Text(
          'Rezultati po treningu',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        for (final point in points.reversed)
          Card(
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: ExpansionTile(
              key: ValueKey(point.sessionId),
              title: Text(
                summary(point).isEmpty ? 'Nema mjerenja' : summary(point),
              ),
              subtitle: Text(
                locale.formatFullDate(point.completedAt.toLocal()),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              children: [ProgressSetDetails(point: point, profile: profile)],
            ),
          ),
      ],
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({
    required this.title,
    required this.entries,
    required this.footer,
  });

  final String title;
  final List<(String, String, String?)> entries;
  final String footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainer,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleLarge),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth >= 480
                    ? (constraints.maxWidth - 12) / 2
                    : constraints.maxWidth;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final (label, value, detail) in entries)
                      SizedBox(
                        width: width,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label, style: theme.textTheme.bodySmall),
                            Text(value, style: theme.textTheme.titleMedium),
                            if (detail != null)
                              Text(detail, style: theme.textTheme.bodySmall),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            Text(footer, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
