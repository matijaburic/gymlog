import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../sync/account_controller.dart';
import '../workout/workout_draft.dart';
import '../workout/workout_repository.dart';
import 'health_chart.dart';
import 'health_metrics.dart';
import 'health_record.dart';
import 'health_service.dart';
import 'health_store.dart';
import 'health_sync.dart';

class HealthPanel extends ConsumerStatefulWidget {
  const HealthPanel({super.key, required this.access, required this.kind});
  final WorkoutAccess? access;
  final HealthKind kind;

  @override
  ConsumerState<HealthPanel> createState() => _HealthPanelState();
}

class _HealthPanelState extends ConsumerState<HealthPanel>
    with WidgetsBindingObserver {
  HealthSnapshot? _snapshot;
  HealthSyncStatus? _status;
  bool _syncing = false,
      _resync = false,
      _saving = false,
      _editing = false,
      _failure = false;
  String? _testName;

  bool get _active =>
      mounted &&
      identical(ref.read(workoutAccessProvider), widget.access) &&
      !(widget.access?.closed ?? false);
  HealthService get _service => ref.read(healthServiceProvider(widget.access));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_active) unawaited(_refresh());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _active) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    if (!_active) return;
    if (_syncing) {
      _resync = true;
      return;
    }
    final service = _service;
    setState(() {
      _syncing = true;
      _failure = false;
    });
    try {
      final local = await service.read();
      if (!_active) return;
      setState(() => _snapshot = local);
      final status = await service.synchronize();
      if (!_active) return;
      final synced = await service.read();
      if (!_active) return;
      setState(() {
        _snapshot = synced;
        _status = status;
      });
    } catch (_) {
      if (_active) setState(() => _failure = true);
    } finally {
      if (_active) {
        setState(() => _syncing = false);
        if (_resync) {
          _resync = false;
          unawaited(_refresh());
        }
      }
    }
  }

  Future<void> _save(HealthRecord record) async {
    if (!_active || _saving) return;
    final service = _service;
    setState(() {
      _saving = true;
      _failure = false;
    });
    try {
      await service.save(record);
      if (!_active) return;
      setState(() => _editing = false);
      final snapshot = await service.read();
      if (!_active) return;
      setState(() => _snapshot = snapshot);
      unawaited(_refresh());
    } catch (_) {
      if (_active) setState(() => _failure = true);
    } finally {
      if (_active) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Bind the service lifetime to this exact account activation.
    ref.watch(healthServiceProvider(widget.access));
    final body = widget.kind == HealthKind.body;
    final records = (_snapshot?.records ?? const <HealthRecord>[])
        .where((record) => record.kind == widget.kind)
        .toList();
    final names = {for (final record in records) record.text('testName')}
        .whereType<String>()
        .toList();
    final selected = names.contains(_testName) ? _testName : names.firstOrNull;
    final selectedRecords = body
        ? records
        : records.where((r) => r.text('testName') == selected).toList();
    final metrics = body
        ? bodyMetrics(records)
        : fitnessMetrics(selectedRecords);
    final locale = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          body ? 'Tjelesna mjerenja' : 'Testovi kondicije',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        if (_snapshot == null && _syncing) const LinearProgressIndicator(),
        if (_failure)
          const Text(
            'Zapis nije moguće dohvatiti ili spremiti. Pokušaj ponovno.',
          ),
        if (widget.access?.uid != null) ...[
          Text(switch (_status) {
            HealthSyncStatus.paused => 'Mjerenja su lokalno spremljena. Sinkronizacija još nije omogućena.',
            HealthSyncStatus.synced => 'Mjerenja su sinkronizirana.',
            HealthSyncStatus.offline =>
              'Izvan mreže. Lokalni zapisi ostaju sačuvani.',
            HealthSyncStatus.incomplete =>
              'Sinkronizacija mjerenja nije potpuna.',
            _ => 'Provjera sinkronizacije mjerenja…',
          }),
          if ((_snapshot?.pending ?? 0) > 0)
            Text('Čeka sinkronizaciju: ${_snapshot!.pending}'),
          if ((_snapshot?.conflicts ?? 0) > 0)
            Text('Zapisi sa sukobom nisu prikazani: ${_snapshot!.conflicts}'),
          if ((_snapshot?.invalid ?? 0) > 0)
            Text('Nepotpuni zapisi: ${_snapshot!.invalid}'),
        ] else
          const Text('Zapisi se čuvaju na ovom uređaju.'),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _saving
                    ? null
                    : () => setState(() => _editing = !_editing),
                icon: Icon(_editing ? Icons.close : Icons.add),
                label: Text(
                  _editing
                      ? 'Odustani'
                      : body
                      ? 'Dodaj mjerenje'
                      : 'Dodaj test',
                ),
              ),
            ),
            IconButton(
              onPressed: _syncing ? null : () => unawaited(_refresh()),
              tooltip: 'Osvježi mjerenja',
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (_editing)
          _HealthForm(
            key: ValueKey(widget.kind),
            kind: widget.kind,
            busy: _saving,
            onSave: _save,
          ),
        if (!body && names.length > 1)
          DropdownButton<String>(
            isExpanded: true,
            value: selected,
            items: [
              for (final name in names)
                DropdownMenuItem(value: name, child: Text(name)),
            ],
            onChanged: (name) => setState(() => _testName = name),
          ),
        if (records.isEmpty && _snapshot != null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('Još nema zapisa.'),
          ),
        if (selectedRecords.isNotEmpty) ...[
          for (final metric in metrics)
            if (selectedRecords.any((record) => metric.reading(record) != null))
              HealthMetricCard(metric: metric, records: selectedRecords),
          Text(
            body ? 'Povijest mjerenja' : 'Povijest testova',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final record in selectedRecords)
            Card(
              child: ListTile(
                title: Text(
                  body
                      ? locale.formatFullDate(record.localDate)
                      : '${record.text('testName')} · ${locale.formatFullDate(record.localDate)}',
                ),
                subtitle: Text(
                  [
                    for (final metric in metrics)
                      if (metric.reading(record) case final value?)
                        '${metric.label}: ${healthValue(value, metric.unit)}',
                    if (record.notes case final note? when note.isNotEmpty)
                      note,
                  ].join('\n'),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _HealthForm extends StatefulWidget {
  const _HealthForm({
    super.key,
    required this.kind,
    required this.busy,
    required this.onSave,
  });
  final HealthKind kind;
  final bool busy;
  final Future<void> Function(HealthRecord) onSave;
  @override
  State<_HealthForm> createState() => _HealthFormState();
}

class _HealthFormState extends State<_HealthForm> {
  final _key = GlobalKey<FormState>();
  final _recordId = newWorkoutId();
  late DateTime _date = DateTime.now();
  final _controllers = <String, TextEditingController>{};
  MuscleUnit? _muscle;
  Vo2Source? _vo2;
  TextEditingController _controller(String key) => _controllers.putIfAbsent(
    key,
    () => TextEditingController(text: key == 'testName' ? 'KF1' : ''),
  );
  bool get _body => widget.kind == HealthKind.body;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  String? _text(String key) {
    final text = _controller(key).text.trim();
    return text.isEmpty ? null : text;
  }

  num? _number(String key) =>
      parseMeasurement(SetField.weight, _controller(key).text).value;

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    if (date != null && mounted) setState(() => _date = date);
  }

  Future<void> _save() async {
    if (widget.busy || !(_key.currentState?.validate() ?? false)) return;
    final id = _recordId;
    final date = healthDate(_date);
    final notes = _text('notes');
    final record = _body
        ? HealthRecord.body(
            id: id,
            date: date,
            notes: notes,
            weightKg: _number('weightKg'),
            bodyFatPercent: _number('bodyFatPercent'),
            muscleMass: _number('muscleMass'),
            muscleUnit: _number('muscleMass') == null ? null : _muscle,
            visceralFat: _number('visceralFat'),
            visceralUnit: _number('visceralFat') == null
                ? null
                : _text('visceralUnit'),
            waistCm: _number('waistCm'),
          )
        : HealthRecord.fitness(
            id: id,
            date: date,
            notes: notes,
            testName: _text('testName')!,
            maxSpeedKmh: _number('maxSpeedKmh'),
            vo2Max: _number('vo2Max'),
            vo2Source: _number('vo2Max') == null ? null : _vo2,
            durationSeconds: parseMeasurement(
              SetField.duration,
              _controller('durationSeconds').text,
            ).value?.toInt(),
          );
    await widget.onSave(record);
  }

  Widget _numeric(
    String key,
    String label, {
    bool percent = false,
    bool seconds = false,
  }) => TextFormField(
    controller: _controller(key),
    enabled: !widget.busy,
    keyboardType: seconds
        ? TextInputType.datetime
        : const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
    validator: (text) {
      final parsed = parseMeasurement(
        seconds ? SetField.duration : SetField.weight,
        text ?? '',
      );
      final value = parsed.value;
      if (!parsed.valid ||
          (value != null && value > 9007199254740991) ||
          (percent && value != null && value > 100)) {
        return 'Unesi valjanu vrijednost.';
      }
      if (key == 'muscleMass' && value == null && _muscle != null) {
        return 'Unesi mišićnu masu ili ostavi jedinicu praznu.';
      }
      if (key == 'vo2Max' && value == null && _vo2 != null) {
        return 'Unesi VO₂max ili odaberi nepoznat način.';
      }
      if (key == 'muscleMass' &&
          value != null &&
          (_muscle == null || (_muscle == MuscleUnit.percent && value > 100))) {
        return 'Odaberi kg ili % i unesi valjanu vrijednost.';
      }
      return null;
    },
  );

  Widget _textField(
    String key,
    String label,
    int max, {
    bool required = false,
  }) => TextFormField(
    controller: _controller(key),
    enabled: !widget.busy,
    maxLength: max,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      counterText: '',
    ),
    validator: (text) {
      if ((text?.length ?? 0) > max) return 'Unos je predugačak.';
      if (required && (text?.trim().isEmpty ?? true)) {
        return 'Unesi naziv testa.';
      }
      if (key == 'visceralUnit' &&
          (text?.trim().isNotEmpty ?? false) &&
          _number('visceralFat') == null) {
        return 'Unesi vrijednost visceralne masti.';
      }
      return null;
    },
  );

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Form(
        key: _key,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              onPressed: widget.busy ? null : _pickDate,
              icon: const Icon(Icons.calendar_today),
              label: Text(
                MaterialLocalizations.of(context).formatCompactDate(_date),
              ),
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth >= 500
                    ? (constraints.maxWidth - 8) / 2
                    : constraints.maxWidth;
                final widgets = <Widget>[
                  if (_body) ...[
                    _numeric('weightKg', 'Tjelesna težina (kg)'),
                    _numeric(
                      'bodyFatPercent',
                      'Tjelesna mast (%)',
                      percent: true,
                    ),
                    _numeric('muscleMass', 'Mišićna masa'),
                    DropdownButtonFormField<MuscleUnit>(
                      initialValue: _muscle,
                      decoration: const InputDecoration(
                        labelText: 'Jedinica mišićne mase',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: null,
                          child: Text('Nije odabrano'),
                        ),
                        DropdownMenuItem(
                          value: MuscleUnit.kg,
                          child: Text('kg'),
                        ),
                        DropdownMenuItem(
                          value: MuscleUnit.percent,
                          child: Text('%'),
                        ),
                      ],
                      onChanged: widget.busy
                          ? null
                          : (value) => setState(() => _muscle = value),
                    ),
                    _numeric('visceralFat', 'Visceralna mast'),
                    _textField(
                      'visceralUnit',
                      'Skala/jedinica visceralne masti',
                      80,
                    ),
                    _numeric('waistCm', 'Opseg struka (cm)'),
                  ] else ...[
                    _textField('testName', 'Naziv testa', 120, required: true),
                    _numeric('maxSpeedKmh', 'Najveća brzina (km/h)'),
                    _numeric('vo2Max', 'VO₂max (ml/kg/min)'),
                    DropdownButtonFormField<Vo2Source>(
                      initialValue: _vo2,
                      decoration: const InputDecoration(
                        labelText: 'Način VO₂max mjerenja',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: null, child: Text('Nepoznato')),
                        DropdownMenuItem(
                          value: Vo2Source.measured,
                          child: Text('Izmjereno'),
                        ),
                        DropdownMenuItem(
                          value: Vo2Source.estimated,
                          child: Text('Procijenjeno'),
                        ),
                      ],
                      onChanged: widget.busy
                          ? null
                          : (value) => setState(() => _vo2 = value),
                    ),
                    _numeric(
                      'durationSeconds',
                      'Trajanje (s ili min:sek)',
                      seconds: true,
                    ),
                  ],
                  _textField('notes', 'Bilješka', 4096),
                ];
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final field in widgets)
                      SizedBox(width: width, child: field),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: widget.busy ? null : () => unawaited(_save()),
              child: const Text('Spremi zapis'),
            ),
          ],
        ),
      ),
    ),
  );
}
