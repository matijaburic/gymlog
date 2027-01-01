import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/backend.dart';
import '../sync/account_controller.dart';
import '../workout/workout_controller.dart' show accountTransitionProvider;
import '../workout/workout_session.dart';
import 'coaching_link.dart';
import 'trainer_feedback.dart';

Future<void> openTrainerFeedback(
  BuildContext context,
  WorkoutAccess access,
  WorkoutSession workout, {
  CoachingMembership? membership,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => TrainerFeedbackDialog(
    access: access,
    workoutId: workout.id,
    membership: membership,
  ),
);

/// Trainer writes and client read-only views have distinct verified scopes.
/// Draft comments stay in this dialog after a failed network write; no
/// stale comment or other actor's draft is loaded from a local cache.
class TrainerFeedbackDialog extends ConsumerStatefulWidget {
  const TrainerFeedbackDialog({
    super.key,
    required this.access,
    required this.workoutId,
    this.membership,
  });
  final WorkoutAccess access;
  final String workoutId;
  final CoachingMembership? membership;
  @override
  ConsumerState<TrainerFeedbackDialog> createState() =>
      _TrainerFeedbackDialogState();
}

class _TrainerFeedbackDialogState extends ConsumerState<TrainerFeedbackDialog>
    with WidgetsBindingObserver {
  final _text = TextEditingController();
  final _drafts = <String, String>{};
  final _records = <String, TrainerFeedback>{};
  WorkoutSession? _workout;
  String _target = 'workout';
  String? _message;
  bool _busy = false, _retired = false, _unavailable = false;
  bool get _trainer => widget.membership == null;
  bool get _active =>
      mounted &&
      !_retired &&
      !widget.access.closed &&
      identical(ref.read(workoutAccessProvider), widget.access) &&
      ref.read(accountProvider).status == AccountStatus.authorized &&
      ref.read(accountTransitionProvider) == null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _text.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && mounted) {
      setState(_retire);
    }
  }

  void _retire() {
    _retired = true;
    _records.clear();
    _drafts.clear();
    _workout = null;
    _text.clear();
    _message = null;
  }

  void _check() {
    if (!_active) throw const SyncCancelled();
  }

  TrainerFeedbackSource _source() {
    final source = ref.read(backendBootstrapProvider).backend?.accounts;
    if (source is! TrainerFeedbackSource) throw const SyncCancelled();
    return source as TrainerFeedbackSource;
  }

  Map<String, String> get _targets => {
    'workout': 'Cijeli trening',
    for (final e in _workout?.exercises ?? const <WorkoutExercise>[])
      feedbackTargetKey(e.exerciseId): e.exerciseName,
  };

  String? _exerciseFor(String target) {
    if (target == 'workout') return null;
    return _workout!.exercises
        .firstWhere((e) => feedbackTargetKey(e.exerciseId) == target)
        .exerciseId;
  }

  void _rememberInput() {
    final saved = _records[_target]?.comment ?? '';
    if (_text.text == saved) {
      _drafts.remove(_target);
    } else {
      _drafts[_target] = _text.text;
    }
  }

  void _restoreInput() {
    _text.text = _drafts[_target] ?? _records[_target]?.comment ?? '';
  }

  Future<void> _load() async {
    if (_busy || !_active) return;
    if (_trainer && _workout != null) _rememberInput();
    setState(() {
      _busy = true;
      _message = null;
      _unavailable = false;
      // Do not display a prior server response during a new authorization.
      _records.clear();
      _workout = null;
    });
    try {
      final source = _source();
      final bundle = _trainer
          ? await source.readTrainerFeedback(
              widget.access.coaching!,
              widget.workoutId,
              _check,
            )
          : await source.readClientFeedback(
              widget.access.uid!,
              widget.membership!,
              widget.workoutId,
              _check,
            );
      _check();
      setState(() {
        _unavailable = bundle == null;
        if (bundle != null) {
          _workout = bundle.workout;
          _records.addAll(bundle.entries);
          if (!_targets.containsKey(_target)) _target = 'workout';
          // Remove no longer applicable unsaved target from the editor,
          // without modifying any stored feedback or workout.
          _restoreInput();
        }
      });
    } catch (_) {
      if (_active) {
        setState(
          () => _message =
              'Povratne informacije nisu dostupne. Provjeri vezu ili pristup.',
        );
      }
    } finally {
      if (mounted && !_retired) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (!_trainer || _busy || !_active || _workout == null) return;
    _rememberInput();
    final proposed = _text.text.trim();
    if (!validFeedbackComment(proposed)) {
      setState(
        () => _message =
            'Komentar može imati najviše $feedbackMaxLength znakova.',
      );
      return;
    }
    final before = _records[_target];
    if (proposed == (before?.comment ?? '')) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final feedback = await _source().saveTrainerFeedback(
        widget.access.coaching!,
        widget.workoutId,
        _exerciseFor(_target),
        proposed,
        expected: before,
        check: _check,
      );
      _check();
      setState(() {
        _records[feedback.key] = feedback;
        _drafts.remove(feedback.key);
        _restoreInput();
        _message = 'Komentar je spremljen.';
      });
    } on FeedbackConflict {
      if (_active) {
        setState(
          () => _message = 'Komentar ili trening promijenjen je na drugom uređaju. Tvoj unos nije prepisan. Osvježi prikaz prije ponovnog spremanja.',
        );
      }
    } on BackendFailure catch (error) {
      if (_active) {
        if (error.kind == BackendFailureKind.network) {
          setState(
            () => _message = 'Komentar nije potvrđen. Unos je zadržan; provjeri vezu i pokušaj ponovno.',
          );
        } else {
          _hideUnconfirmedFeedback();
        }
      }
    } catch (_) {
      // An unknown error (including a Web bridge error) cannot establish that
      // the relationship or feedback capability remains authorized.
      if (_active) _hideUnconfirmedFeedback();
    } finally {
      if (mounted && !_retired) setState(() => _busy = false);
    }
  }

  void _hideUnconfirmedFeedback() {
    setState(() {
      // Preserve only explicitly changed text for this still-active actor.
      // Clearing the workout also disables target selection and further saves
      // until a fresh server read grants access.
      _records.clear();
      _workout = null;
      _text.clear();
      _message = 'Pristup komentarima nije potvrđen. Tvoj unos je zadržan. Osvježi prikaz.';
    });
  }

  Future<void> _close() async {
    if (_busy && !_retired) return;
    if (_trainer && !_retired && _workout != null) _rememberInput();
    if (!_retired && _drafts.isNotEmpty) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Odbaciti nespremljene komentare?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Ostani'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Odbaci'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountProvider);
    final access = ref.watch(workoutAccessProvider);
    final transitioning = ref.watch(accountTransitionProvider) != null;
    if (!_retired &&
        (!identical(access, widget.access) ||
            widget.access.closed ||
            account.status != AccountStatus.authorized ||
            transitioning)) {
      // Never show retained foreign content on a changed activation.
      _retired = true;
      _records.clear();
      _drafts.clear();
      _workout = null;
      _message = null;
    }
    final workout = _workout;
    return Dialog.fullscreen(
      child: PopScope(
        canPop: _retired || (!_busy && _drafts.isEmpty),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Povratne informacije trenera'),
            leading: IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Zatvori komentare',
              onPressed: _busy && !_retired ? null : _close,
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
                        'Pristup nije potvrđen. Ponovno otvori komentare kad budeš povezan.',
                      )
                    else ...[
                      if (_busy) const LinearProgressIndicator(),
                      if (_unavailable)
                        const Text('Povratne informacije još nisu dostupne.'),
                      if (_message != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(_message!),
                        ),
                      if (workout != null) ...[
                        Text(
                          MaterialLocalizations.of(context)
                              .formatFullDate(workout.completedAt!.toLocal()),
                        ),
                        if (_trainer) ...[
                          const SizedBox(height: 12),
                          DropdownButton<String>(
                            isExpanded: true,
                            value: _target,
                            items: [
                              for (final entry in _targets.entries)
                                DropdownMenuItem(
                                  value: entry.key,
                                  child: Text(entry.value),
                                ),
                            ],
                            onChanged: _busy
                                ? null
                                : (value) {
                                    if (value == null) return;
                                    _rememberInput();
                                    setState(() {
                                      _target = value;
                                      _restoreInput();
                                      _message = null;
                                    });
                                  },
                          ),
                          TextField(
                            controller: _text,
                            enabled: !_busy,
                            maxLines: 5,
                            maxLength: feedbackMaxLength,
                            decoration: const InputDecoration(
                              labelText: 'Komentar',
                              alignLabelWithHint: true,
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (_) => setState(_rememberInput),
                          ),
                          if (_records[_target] case final saved?
                              when saved.comment.isNotEmpty &&
                                  _drafts.containsKey(_target))
                            Text('Trenutno spremljeno: ${saved.comment}'),
                          FilledButton(
                            onPressed:
                                _busy ||
                                    _text.text.trim() ==
                                        (_records[_target]?.comment ?? '')
                                ? null
                                : _save,
                            child: const Text('Spremi komentar'),
                          ),
                          if (_drafts.length > 1)
                            Text('Nespremljeni komentari: ${_drafts.length}'),
                        ],
                        const SizedBox(height: 12),
                        for (final row in _records.values.where(
                          (r) => r.comment.isNotEmpty,
                        ))
                          Card(
                            child: ListTile(
                              title: Text(_targets[row.key] ?? 'Ranija vježba'),
                              subtitle: Text(row.comment),
                            ),
                          ),
                        if (!_trainer &&
                            !_records.values.any((r) => r.comment.isNotEmpty))
                          const Text('Trener još nije ostavio komentar.'),
                      ],
                      TextButton(
                        onPressed: _busy ? null : _load,
                        child: const Text('Osvježi komentare'),
                      ),
                    ],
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
