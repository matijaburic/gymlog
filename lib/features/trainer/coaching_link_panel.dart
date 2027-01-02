import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/backend.dart';
import '../health/health_chart.dart';
import '../health/health_metrics.dart';
import '../health/health_record.dart';
import '../history/history_workout_summary.dart';
import '../progress/exercise_progress.dart';
import '../progress/modality_progress.dart';
import '../progress/progress_screen.dart';
import '../sync/account_controller.dart';
import '../workout/exercise_catalog.dart';
import '../workout/custom_exercise.dart';
import '../workout/workout_controller.dart';
import 'coaching_link.dart';
import 'personal_workout_share_dialog.dart' show personalShareTargetsProvider;
import '../programs/linked_programs.dart';
import '../programs/linked_program_dialog.dart';
import 'trainer_roster.dart';
import 'trainer_feedback.dart';
import 'trainer_feedback_dialog.dart';

final coachingLinkCapabilityProvider = FutureProvider.autoDispose
    .family<bool, WorkoutAccess>((ref, access) async {
      final source = ref.read(accountProvider.notifier).source;
      final account = ref.watch(accountProvider);
      final transitioning = ref.watch(accountTransitionProvider) != null;
      if (source is! CoachingLinkSource ||
          access.uid == null ||
          transitioning ||
          account.status != AccountStatus.authorized ||
          !identical(account.access, access)) {
        return false;
      }
      void check() {
        access.check();
        if (!ref.mounted ||
            !identical(ref.read(personalWorkoutAccessProvider), access) ||
            ref.read(accountProvider).status != AccountStatus.authorized ||
            ref.read(accountTransitionProvider) != null) {
          throw const SyncCancelled();
        }
      }

      check();
      final enabled = await (source as CoachingLinkSource).linkCapability(
        access.uid!,
        check,
      );
      check();
      return enabled;
    });

String _linkError(Object error) => error is FormatException
    ? 'Provjeri kod pozivnice.'
    : error is BackendFailure && error.kind == BackendFailureKind.network
    ? 'Nema potvrde s poslužitelja. Osvježi prikaz prije ponovnog pokušaja.'
    : 'Povezivanje nije dostupno. Provjeri pristup i valjanost pozivnice.';

/// Private token issuance belongs only to the exact active trainer/client
/// row. No email, automatic sharing or local durable bearer-token cache.
class TrainerInvitationControl extends ConsumerStatefulWidget {
  const TrainerInvitationControl({
    super.key,
    required this.access,
    required this.client,
    required this.source,
    required this.disabled,
  });
  final WorkoutAccess access;
  final ClientProfile client;
  final CoachingLinkSource source;
  final bool disabled;

  @override
  ConsumerState<TrainerInvitationControl> createState() =>
      _TrainerInvitationControlState();
}

class _TrainerInvitationControlState
    extends ConsumerState<TrainerInvitationControl> {
  CoachingInvitation? _invitation;
  CoachingLinkStatus? _status;
  bool _busy = false;
  String? _message;

  void _check() {
    widget.access.check();
    if (!mounted ||
        !identical(ref.read(personalWorkoutAccessProvider), widget.access) ||
        ref.read(accountProvider).status != AccountStatus.authorized ||
        ref.read(accountTransitionProvider) != null ||
        widget.client.archived) {
      throw const SyncCancelled();
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      _check();
      await action();
      _check();
    } on SyncCancelled {
      return;
    } catch (error) {
      if (mounted && !widget.access.closed) {
        setState(() => _message = _linkError(error));
      }
    } finally {
      if (mounted && !widget.access.closed) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy =
        _busy ||
        widget.disabled ||
        ref.watch(accountTransitionProvider) != null;
    final invitation = _invitation;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_status == CoachingLinkStatus.linked)
            const Text('Račun klijenta je povezan.')
          else if (_status == CoachingLinkStatus.revoked)
            const Text('Pristup je opozvan.')
          else if (invitation == null)
            TextButton.icon(
              onPressed: busy
                  ? null
                  : () => _act(() async {
                      final result = await widget.source.issueInvitation(
                        widget.access.uid!,
                        widget.client.id,
                        _check,
                      );
                      _check();
                      setState(() {
                        _invitation = result;
                        _status = CoachingLinkStatus.unlinked;
                      });
                    }),
              icon: const Icon(Icons.link),
              label: const Text('Pozovi klijenta da poveže račun'),
            )
          else ...[
            Text('Pozivnica za ${widget.client.name} (vrijedi 1 sat)'),
            SelectableText(
              invitation.token,
              key: const ValueKey('coaching-invite-token'),
            ),
            const Text(
              'Podijeli kod samo s tim klijentom. Prikazuje se samo dok je ovaj prikaz otvoren.',
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => _act(() async {
                      await widget.source.cancelInvitation(
                        widget.access.uid!,
                        invitation.token,
                        _check,
                      );
                      _check();
                      setState(() => _invitation = null);
                    }),
              child: const Text('Poništi pozivnicu'),
            ),
          ],
          TextButton(
            onPressed: busy
                ? null
                : () => _act(() async {
                    final status = await widget.source.trainerLinkStatus(
                      widget.access.uid!,
                      widget.client.id,
                      _check,
                    );
                    _check();
                    setState(() {
                      _status = status;
                      if (status != CoachingLinkStatus.unlinked) {
                        _invitation = null;
                      }
                    });
                  }),
            child: const Text('Provjeri povezivanje računa'),
          ),
          if (_message case final message?) Text(message),
        ],
      ),
    );
  }
}

/// Every linked read comes freshly from the server. Nothing from this
/// subtree is stored in the user's personal/workout/health repositories.
class CoachingLinkPanel extends ConsumerStatefulWidget {
  const CoachingLinkPanel({
    super.key,
    required this.access,
    required this.source,
  });
  final WorkoutAccess access;
  final CoachingLinkSource source;

  @override
  ConsumerState<CoachingLinkPanel> createState() => _CoachingLinkPanelState();
}

class _CoachingLinkPanelState extends ConsumerState<CoachingLinkPanel>
    with WidgetsBindingObserver {
  final _code = TextEditingController();
  bool _expanded = false;
  bool _busy = false;
  String? _message;
  CoachingInvitation? _preview;
  List<CoachingMembership> _memberships = const [];
  SharedCoachingHistory? _history;
  CoachingMembership? _revokeTarget;
  final _revokedTokens = <String>{};
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _code.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && mounted) {
      // Do not retain linked health or workout values on a backgrounded UI.
      _generation++;
      setState(() {
        _expanded = false;
        _history = null;
        _revokeTarget = null;
        _preview = null;
        _memberships = const [];
        _revokedTokens.clear();
        _code.clear();
        _busy = false;
        _message = null;
      });
    }
  }

  void _check(int generation) {
    widget.access.check();
    if (!mounted ||
        generation != _generation ||
        !identical(ref.read(personalWorkoutAccessProvider), widget.access) ||
        ref.read(accountProvider).status != AccountStatus.authorized ||
        ref.read(accountTransitionProvider) != null) {
      throw const SyncCancelled();
    }
  }

  Future<void> _act(Future<void> Function(void Function()) action) async {
    if (_busy) return;
    final generation = ++_generation;
    void check() => _check(generation);
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      check();
      await action(check);
      check();
    } on SyncCancelled {
      return;
    } catch (error) {
      if (mounted && generation == _generation && !widget.access.closed) {
        setState(() {
          _history = null;
          _message = _linkError(error);
        });
      }
    } finally {
      if (mounted && generation == _generation && !widget.access.closed) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _loadMembers(void Function() check) async {
    final members = await widget.source.memberships(widget.access.uid!, check);
    check();
    setState(() => _memberships = members);
  }

  void _open() {
    setState(() => _expanded = true);
    _act(_loadMembers);
  }

  Future<void> _loadHistory(CoachingMembership membership) =>
      _act((check) async {
        setState(() {
          _history = null;
          _revokeTarget = null;
        });
        final history = await widget.source.sharedHistory(
          widget.access.uid!,
          membership,
          check,
        );
        check();
        setState(() {
          _history = history;
          if (history.revoked) _revokedTokens.add(membership.token);
        });
      });

  @override
  Widget build(BuildContext context) {
    ref.listen(coachingLinkCapabilityProvider(widget.access), (previous, next) {
      if (next.asData?.value != true && _expanded) {
        _generation++;
        setState(() {
          _expanded = false;
          _history = null;
          _preview = null;
          _memberships = const [];
          _revokedTokens.clear();
          _code.clear();
          _message = null;
          _busy = false;
          _revokeTarget = null;
        });
      }
    });
    final enabled =
        ref
            .watch(coachingLinkCapabilityProvider(widget.access))
            .asData
            ?.value ==
        true;
    if (!enabled) return const SizedBox.shrink();
    final disabled = _busy || ref.watch(accountTransitionProvider) != null;
    final preview = _preview;
    final history = _history;
    final locale = MaterialLocalizations.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextButton.icon(
              onPressed: disabled
                  ? null
                  : () {
                      if (_expanded) {
                        _generation++;
                        setState(() {
                          _expanded = false;
                          _history = null;
                          _preview = null;
                          _memberships = const [];
                          _revokedTokens.clear();
                          _revokeTarget = null;
                          _code.clear();
                          _message = null;
                        });
                      } else {
                        _open();
                      }
                    },
              icon: const Icon(Icons.link),
              label: const Text('Treninzi s trenerom'),
            ),
            if (_expanded) ...[
              const Text(
                'Unesi kod koji ti je trener dao. Svoje treninge možeš podijeliti s trenerom po vlastitom izboru.',
              ),
              TextField(
                controller: _code,
                enabled: !disabled && preview == null,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Kod pozivnice'),
              ),
              if (preview == null)
                OutlinedButton(
                  onPressed: disabled
                      ? null
                      : () => _act((check) async {
                          final token = _code.text.trim().toLowerCase();
                          if (!coachingTokenPattern.hasMatch(token)) {
                            throw const FormatException('Invalid token');
                          }
                          final result = await widget.source.previewInvitation(
                            widget.access.uid!,
                            token,
                            check,
                          );
                          check();
                          setState(() => _preview = result);
                        }),
                  child: const Text('Provjeri pozivnicu'),
                )
              else ...[
                Text(
                  'Kod vrijedi do ${locale.formatCompactDate(preview.expiresAt.toLocal())} ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(preview.expiresAt.toLocal()))}.',
                ),
                const Text(
                  'Potvrdom povezuješ račun s postojećim profilom klijenta. Trener nastavlja unositi klijentske treninge; ti ih možeš pregledavati. Postojeće osobne treninge možeš naknadno podijeliti iz Povijesti.',
                ),
                FilledButton(
                  onPressed: disabled
                      ? null
                      : () => _act((check) async {
                          await widget.source.claimInvitation(
                            widget.access.uid!,
                            preview,
                            check,
                          );
                          check();
                          setState(() {
                            _preview = null;
                            _code.clear();
                            _message = 'Račun je povezan.';
                          });
                          ref.invalidate(
                            personalShareTargetsProvider(widget.access),
                          );
                          await _loadMembers(check);
                        }),
                  child: const Text('Potvrdi povezivanje'),
                ),
                TextButton(
                  onPressed: disabled
                      ? null
                      : () => setState(() {
                          _preview = null;
                          _code.clear();
                        }),
                  child: const Text('Odustani'),
                ),
              ],
              const Divider(),
              if (_memberships.isEmpty && !_busy)
                const Text('Nema povezanih trenera.'),
              for (final member in _memberships) ...[
                ListTile(
                  key: ValueKey(member.token),
                  title: Text(
                    'Trener · ${locale.formatCompactDate(member.linkedAt.toLocal())}',
                  ),
                  subtitle: Text(
                    _revokedTokens.contains(member.token)
                        ? 'Pristup trenera je opozvan'
                        : 'Povezana povijest treninga',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: disabled ? null : () => _loadHistory(member),
                ),
                if (!_revokedTokens.contains(member.token) &&
                    widget.source is LinkedProgramSource)
                  TextButton.icon(
                    onPressed: disabled
                        ? null
                        : () => showDialog<void>(
                            context: context,
                            builder: (_) => LinkedProgramDialog(
                              access: widget.access,
                              membership: member,
                              source: widget.source as LinkedProgramSource,
                            ),
                          ),
                    icon: const Icon(Icons.assignment_outlined),
                    label: const Text('Dodijeljeni programi'),
                  ),
                // The exact immutable membership, not the availability of
                // workout or health records, is the basis for revocation.
                if (!_revokedTokens.contains(member.token))
                  if (_revokeTarget?.token != member.token)
                    OutlinedButton(
                      onPressed: disabled
                          ? null
                          : () => setState(() => _revokeTarget = member),
                      child: const Text('Opozovi pristup trenera'),
                    )
                  else ...[
                    const Text(
                      'Opoziv zaustavlja budući pristup trenera. Ranije spremljeni treninzi ostaju ti dostupni.',
                    ),
                    OutlinedButton(
                      onPressed: disabled
                          ? null
                          : () => _act((check) async {
                              await widget.source.revokeCoaching(
                                widget.access.uid!,
                                member,
                                check,
                              );
                              check();
                              ref.invalidate(
                                personalShareTargetsProvider(widget.access),
                              );
                              setState(() {
                                _revokedTokens.add(member.token);
                                _revokeTarget = null;
                                if (_history?.membership.token ==
                                    member.token) {
                                  _history = null;
                                }
                                _message = 'Pristup trenera je opozvan. Spremljeni treninzi ostaju ti dostupni.';
                              });
                            }),
                      child: const Text('Potvrdi opoziv'),
                    ),
                    TextButton(
                      onPressed: disabled
                          ? null
                          : () => setState(() => _revokeTarget = null),
                      child: const Text('Odustani od opoziva'),
                    ),
                  ],
              ],
              if (history != null) ...[
                const Divider(),
                Text(
                  history.revoked
                      ? 'Spremljena povijest nakon opoziva'
                      : 'Povezani klijentski treninzi',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Text(
                  'Samo za pregled. Tvoji osobni treninzi ostaju odvojeni.',
                ),
                TextButton(
                  onPressed: disabled
                      ? null
                      : () => _loadHistory(history.membership),
                  child: const Text('Osvježi povijest'),
                ),
                _SharedHistoryView(key: ValueKey(history), history: history),
              ],
              if (_busy) const LinearProgressIndicator(),
              if (_message case final message?) Text(message),
            ],
          ],
        ),
      ),
    );
  }
}

class _SharedHistoryView extends ConsumerStatefulWidget {
  const _SharedHistoryView({super.key, required this.history});
  final SharedCoachingHistory history;

  @override
  ConsumerState<_SharedHistoryView> createState() => _SharedHistoryViewState();
}

class _SharedHistoryViewState extends ConsumerState<_SharedHistoryView> {
  int _tab = 0;
  String? _exerciseId;
  ProgressVariant? _variant;
  CarryVariant? _carry;

  @override
  Widget build(BuildContext context) {
    final history = widget.history;
    final access = ref.watch(personalWorkoutAccessProvider);
    final feedbackAvailable =
        access != null &&
        !access.closed &&
        access.uid == history.membership.clientUid &&
        ref.watch(backendBootstrapProvider).backend?.accounts
            is TrainerFeedbackSource;
    final locale = MaterialLocalizations.of(context);
    // The linked reader can reconstruct custom metadata only from records
    // this particular shared-history response has already authorized.
    final catalog = [
      ...predefinedExercises,
      ...customExercisesInHistory(history.workouts),
    ];
    final used = {
      for (final session in history.workouts)
        for (final exercise in session.exercises)
          exercise.exerciseId: exercise.exerciseName,
    };
    final body = history.measurements
        .where((r) => r.kind == HealthKind.body)
        .toList();
    final tests = history.measurements
        .where((r) => r.kind == HealthKind.fitness)
        .toList();
    final selected = catalog.where((e) => e.id == _exerciseId).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (history.unreadableRecords > 0)
          Text(
            'Neki zapisi nisu čitljivi (${history.unreadableRecords}). Prikaz možda nije potpun.',
          ),
        Wrap(
          spacing: 6,
          children: [
            for (final (index, label) in [
              'Povijest',
              'Napredak',
              'Mjerenja',
              'Testovi',
            ].indexed)
              ChoiceChip(
                label: Text(label),
                selected: _tab == index,
                onSelected: (_) => setState(() => _tab = index),
              ),
          ],
        ),
        if (_tab == 0) ...[
          if (history.workouts.isEmpty) const Text('Nema zapisanih treninga.'),
          for (final session in history.workouts)
            Card(
              child: ExpansionTile(
                key: ValueKey(session.id),
                title: Text(
                  locale.formatFullDate(session.completedAt!.toLocal()),
                ),
                childrenPadding: const EdgeInsets.all(12),
                children: [
                  HistoryWorkoutSummary(session: session),
                  if (feedbackAvailable)
                    TextButton.icon(
                      onPressed: () => openTrainerFeedback(
                        context,
                        access,
                        session,
                        membership: history.membership,
                      ),
                      icon: const Icon(Icons.chat_bubble_outline),
                      label: const Text('Komentari trenera'),
                    ),
                ],
              ),
            ),
        ] else if (_tab == 1) ...[
          DropdownButton<String>(
            isExpanded: true,
            value: _exerciseId,
            hint: const Text('Odaberi vježbu'),
            items: [
              for (final entry in used.entries)
                DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            onChanged: (value) => setState(() {
              _exerciseId = value;
              _variant = null;
              _carry = null;
            }),
          ),
          if (selected == null && _exerciseId != null)
            const Text(
              'Vrsta mjerenja nije definirana za ovu vježbu. Pogledaj zapis u povijesti.',
            )
          else if (selected != null) ...[
            if (metricsFor(selected.measurementProfile).isNotEmpty)
              _modality(
                calculateModalityProgress(
                  history.workouts,
                  selected.id,
                  selected.measurementProfile,
                  selectedCarry: _carry,
                ),
              )
            else
              _strength(
                calculateExerciseProgress(
                  history.workouts,
                  selected.id,
                  selectedVariant: _variant,
                ),
              ),
          ],
        ] else if (!history.healthAvailable)
          const Text('Mjerenja i testovi trenutačno nisu dostupni.')
        else if (_tab == 2) ...[
          for (final metric in bodyMetrics(body))
            if (body.any((r) => metric.reading(r) != null))
              HealthMetricCard(metric: metric, records: body),
          for (final record in body)
            _healthRecord(record, bodyMetrics([record])),
          if (body.isEmpty) const Text('Nema mjerenja.'),
        ] else ...[
          for (final name in tests.map((r) => r.text('testName')).toSet()) ...[
            Text(name ?? 'Test'),
            for (final metric in fitnessMetrics(
              tests.where((r) => r.text('testName') == name).toList(),
            ))
              if (tests.any(
                (r) => r.text('testName') == name && metric.reading(r) != null,
              ))
                HealthMetricCard(
                  metric: metric,
                  records: tests
                      .where((r) => r.text('testName') == name)
                      .toList(),
                ),
          ],
          for (final record in tests)
            _healthRecord(record, fitnessMetrics([record])),
          if (tests.isEmpty) const Text('Nema testova.'),
        ],
      ],
    );
  }

  Widget _healthRecord(HealthRecord record, List<HealthMetric> metrics) => Card(
    child: ListTile(
      title: Text('${record.text('testName') ?? 'Mjerenje'} · ${record.date}'),
      subtitle: Text(
        [
          for (final metric in metrics)
            if (metric.reading(record) case final value?)
              '${metric.label}: ${healthValue(value, metric.unit)}',
          ?record.notes,
        ].join('\n'),
      ),
    ),
  );

  Widget _modality(ModalityProgress progress) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (progress.carries.length > 1)
        DropdownButton<CarryVariant>(
          isExpanded: true,
          value: progress.selectedCarry,
          items: [
            for (final carry in progress.carries)
              DropdownMenuItem(
                value: carry,
                child: Text(carryVariantLabel(carry)),
              ),
          ],
          onChanged: (value) => setState(() => _carry = value),
        ),
      ModalityProgressResults(progress: progress),
    ],
  );

  Widget _strength(ExerciseProgress progress) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (progress.variants.length > 1)
        DropdownButton<ProgressVariant>(
          isExpanded: true,
          value: progress.variant,
          items: [
            for (final variant in progress.variants)
              DropdownMenuItem(
                value: variant,
                child: Text(progressVariantLabel(variant)),
              ),
          ],
          onChanged: (value) => setState(() => _variant = value),
        ),
      ExerciseProgressResults(progress: progress),
    ],
  );
}
