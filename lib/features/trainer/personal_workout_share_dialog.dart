import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../sync/account_controller.dart';
import '../sync/workout_sync.dart';
import '../workout/workout_session.dart';
import '../workout/workout_controller.dart' show accountTransitionProvider;
import 'personal_workout_sharing.dart';

PersonalWorkoutShareSource? _source(Ref ref) {
  final source = ref.read(accountProvider.notifier).source;
  return source is PersonalWorkoutShareSource
      ? source as PersonalWorkoutShareSource
      : null;
}

final personalShareTargetsProvider = FutureProvider.autoDispose
    .family<List<PersonalShareTarget>, WorkoutAccess>((ref, access) async {
      final source = _source(ref);
      if (source == null ||
          access.coaching != null ||
          access.uid == null ||
          ref.watch(accountProvider).status != AccountStatus.authorized ||
          ref.watch(accountTransitionProvider) != null ||
          !identical(ref.watch(workoutAccessProvider), access)) {
        return [];
      }
      void check() {
        access.check();
        if (!ref.mounted ||
            !identical(ref.read(workoutAccessProvider), access) ||
            ref.read(accountTransitionProvider) != null) {
          throw const SyncCancelled();
        }
      }

      check();
      final targets = await source.personalShareTargets(access.uid!, check);
      check();
      return targets;
    });

/// Live read-only view; never put the returned foreign data into the coach's
/// offline repository, sync queue, template store or assignment history.
final sharedPersonalHistoryProvider = FutureProvider.autoDispose
    .family<List<SharedPersonalWorkout>, WorkoutAccess>((ref, access) async {
      final source = _source(ref);
      final subject = access.coaching;
      if (source == null ||
          subject == null ||
          ref.watch(accountProvider).status != AccountStatus.authorized ||
          ref.watch(accountTransitionProvider) != null ||
          !identical(ref.watch(workoutAccessProvider), access)) {
        return [];
      }
      final lifecycle = AppLifecycleListener(
        onStateChange: (_) {
          if (ref.mounted) ref.invalidateSelf();
        },
      );
      ref.onDispose(lifecycle.dispose);
      bool foreground() =>
          WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      if (!foreground()) return [];
      void check() {
        access.check();
        if (!ref.mounted ||
            !foreground() ||
            !identical(ref.read(workoutAccessProvider), access) ||
            ref.read(accountTransitionProvider) != null) {
          throw const SyncCancelled();
        }
      }

      check();
      final rows = await source.readSharedPersonalWorkouts(subject, check);
      check();
      return rows;
    });

Future<void> showPersonalWorkoutSharing(
  BuildContext context,
  WorkoutAccess access,
  List<WorkoutSession> sessions, {
  bool justFinished = false,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _SharingDialog(
    access: access,
    sessions: sessions,
    justFinished: justFinished,
  ),
);

class _SharingDialog extends ConsumerStatefulWidget {
  const _SharingDialog({
    required this.access,
    required this.sessions,
    required this.justFinished,
  });
  final WorkoutAccess access;
  final List<WorkoutSession> sessions;
  final bool justFinished;
  @override
  ConsumerState<_SharingDialog> createState() => _SharingDialogState();
}

class _SharingDialogState extends ConsumerState<_SharingDialog>
    with WidgetsBindingObserver {
  PersonalShareTarget? _target;
  final _label = TextEditingController();
  final _inviteCode = TextEditingController();
  int _targetCount = 0;
  bool get _mayAdd =>
      _target?.canCreate == true &&
      (_targetCount == 1 || (_targetCount > 1 && _target?.label != null));
  Set<String> _original = {};
  Set<String> _selected = {};
  bool _busy = false;
  bool _loaded = false;
  bool _attempted = false;
  String? _message;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _label.dispose();
    _inviteCode.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && mounted) {
      _generation++;
      setState(() {
        _target = null;
        _label.clear();
        _inviteCode.clear();
        _loaded = false;
        _busy = false;
        _message = null;
        _original = {};
        _selected = {};
      });
    }
  }

  bool get _foreground =>
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _check(int generation) {
    widget.access.check();
    if (!mounted ||
        !_foreground ||
        generation != _generation ||
        !identical(ref.read(workoutAccessProvider), widget.access) ||
        ref.read(accountTransitionProvider) != null ||
        ref.read(accountProvider).status != AccountStatus.authorized) {
      throw const SyncCancelled();
    }
  }

  Future<void> _select(PersonalShareTarget target) async {
    final generation = ++_generation;
    setState(() {
      _target = target;
      _label.clear();
      _inviteCode.clear();
      _busy = true;
      _loaded = false;
      _message = null;
      _original = {};
      _selected = {};
    });
    try {
      _check(generation);
      final source =
          ref.read(accountProvider.notifier).source
              as PersonalWorkoutShareSource;
      final ids = await source.sharedPersonalIds(
        target.membership,
        () => _check(generation),
      );
      _check(generation);
      final visible = widget.sessions.map((session) => session.id).toSet();
      setState(() {
        _original = ids.intersection(visible);
        _selected = {..._original};
        if (widget.justFinished &&
            target.canCreate &&
            (_targetCount == 1 || target.label != null)) {
          _selected.addAll(visible);
        }
        _loaded = true;
      });
    } catch (_) {
      if (mounted && generation == _generation && !widget.access.closed) {
        setState(
          () => _message =
              'Dijeljenje nije dostupno. Treninzi ostaju spremljeni kod tebe.',
        );
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  Future<void> _apply() async {
    final target = _target;
    if (target == null || !_loaded || _busy) return;
    final generation = ++_generation;
    final add = _selected.difference(_original);
    final remove = _original.difference(_selected);
    if (add.isNotEmpty && !_mayAdd) return;
    setState(() {
      _busy = true;
      _attempted = true;
      _message = null;
    });
    try {
      _check(generation);
      final source =
          ref.read(accountProvider.notifier).source
              as PersonalWorkoutShareSource;
      // Personal completion and upload do not depend on the share succeeding.
      if (add.isNotEmpty) {
        await ref
            .read(workoutSyncProvider)
            ?.request(reconcile: true, deliberate: true);
      }
      _check(generation);
      for (final id in remove) {
        await source.setPersonalWorkoutShare(
          target.membership,
          widget.sessions.firstWhere((session) => session.id == id),
          false,
          () => _check(generation),
        );
        _check(generation);
        _original.remove(id);
      }
      for (final id in add) {
        await source.setPersonalWorkoutShare(
          target.membership,
          widget.sessions.firstWhere((session) => session.id == id),
          true,
          () => _check(generation),
        );
        _check(generation);
        _original.add(id);
      }
      if (mounted) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        Navigator.of(context).pop();
        messenger?.showSnackBar(
          const SnackBar(content: Text('Dijeljenje je spremljeno.')),
        );
      }
    } catch (_) {
      if (mounted && generation == _generation && !widget.access.closed) {
        setState(
          () => _message = 'Nisu potvrđene sve promjene dijeljenja. Treninzi su spremljeni. Odaberi trenera ponovno za provjeru i ponovni pokušaj.',
        );
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  Future<void> _nameTarget() async {
    final target = _target;
    final label = _label.text.trim();
    if (target == null || _busy) return;
    if (label.isEmpty ||
        label.length > 120 ||
        _inviteCode.text.trim().toLowerCase() != target.token) {
      setState(
        () => _message = 'Provjeri ime trenera i cijeli kod pozivnice koji ti je trener dao.',
      );
      return;
    }
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      _check(generation);
      final source =
          ref.read(accountProvider.notifier).source
              as PersonalWorkoutShareSource;
      await source.namePersonalShareTarget(
        target.membership,
        label,
        () => _check(generation),
      );
      _check(generation);
      ref.invalidate(personalShareTargetsProvider(widget.access));
      await _select(
        PersonalShareTarget(
          target.membership,
          canCreate: target.canCreate,
          label: label,
        ),
      );
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(
          () => _message = 'Ime trenera nije spremljeno. Pokušaj ponovno.',
        );
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  // Declining a new share is not the same as withdrawing an existing one.
  // Recheck the sole relationship before claiming that this workout is private.
  Future<void> _keepPrivate() async {
    final target = _target;
    if (target == null || !_loaded || _busy || _targetCount != 1) return;
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      _check(generation);
      final source =
          ref.read(accountProvider.notifier).source
              as PersonalWorkoutShareSource;
      final freshTargets = await source.personalShareTargets(
        widget.access.uid!,
        () => _check(generation),
      );
      _check(generation);
      if (freshTargets.length != 1 ||
          freshTargets.single.token != target.token) {
        ref.invalidate(personalShareTargetsProvider(widget.access));
        throw const SyncCancelled();
      }
      final ids = await source.sharedPersonalIds(
        target.membership,
        () => _check(generation),
      );
      _check(generation);
      final visible = widget.sessions.map((session) => session.id).toSet();
      final shared = ids.intersection(visible);
      if (shared.isEmpty) {
        if (mounted) Navigator.of(context).pop();
        return;
      }
      setState(() {
        _original = shared;
        _selected = {...shared};
        _message = 'Trening je već podijeljen. Ako ga želiš zadržati samo za sebe, potvrdi prestanak dijeljenja.';
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _attempted = true;
          _message = 'Trenutno nije moguće potvrditi stanje dijeljenja. Provjeri ga u Povijesti.';
        });
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current =
        identical(ref.watch(workoutAccessProvider), widget.access) &&
        ref.watch(accountTransitionProvider) == null &&
        !widget.access.closed;
    if (!current) {
      return AlertDialog(
        content: const Text('Radni prostor je promijenjen.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Zatvori'),
          ),
        ],
      );
    }
    final targets = ref.watch(personalShareTargetsProvider(widget.access));
    final members = targets.isLoading
        ? const <PersonalShareTarget>[]
        : targets.asData?.value ?? [];
    _targetCount = members.length;
    if (_foreground &&
        members.length == 1 &&
        _target == null &&
        !_busy &&
        _message == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _target == null && !_busy && !widget.access.closed) {
          _select(members.single);
        }
      });
    }
    final locale = MaterialLocalizations.of(context);
    final single = widget.sessions.length == 1;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(
          single
              ? 'Podijeli trening s trenerom'
              : 'Podijeli postojeće treninge',
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Trener vidi samo odabrane treninge. Tvoja povijest ostaje nepromijenjena.',
                ),
                if (targets.isLoading) const LinearProgressIndicator(),
                if (targets.hasError)
                  const Text(
                    'Treneri trenutno nisu dostupni. Stanje dijeljenja nije potvrđeno.',
                  ),
                if (!targets.isLoading && !targets.hasError && members.isEmpty)
                  const Text('Nema povezanih trenera za dijeljenje.'),
                for (final member in members)
                  ListTile(
                    selected: member.token == _target?.token,
                    leading: Icon(
                      member.token == _target?.token
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                    ),
                    title: Text(
                      member.label ??
                          'Trener · ${locale.formatCompactDate(member.membership.linkedAt.toLocal())}',
                    ),
                    subtitle: Text(
                      member.canCreate
                          ? 'Povezivanje: ${member.token.substring(member.token.length - 6)}'
                          : 'Dostupan samo prestanak dijeljenja',
                    ),
                    onTap: _busy ? null : () => _select(member),
                  ),
                if (_busy) const LinearProgressIndicator(),
                if (_message != null) Text(_message!),
                if (_loaded &&
                    _target != null &&
                    _targetCount > 1 &&
                    _target!.canCreate &&
                    _target!.label == null) ...[
                  const Text(
                    'Za više trenera prvo potvrdi ime i cijeli kod pozivnice kako bi znao kome daješ pristup.',
                  ),
                  TextField(
                    controller: _label,
                    maxLength: 120,
                    decoration: const InputDecoration(labelText: 'Ime trenera'),
                  ),
                  TextField(
                    controller: _inviteCode,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'Cijeli kod pozivnice',
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _nameTarget,
                    child: const Text('Potvrdi trenera'),
                  ),
                ],
                if (_loaded) ...[
                  if (!_mayAdd)
                    const Text(
                      'Možeš ukloniti postojeće dijeljenje, ali ne možeš dodati nove treninge.',
                    ),
                  if (!single)
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _selected =
                                  !_mayAdd ||
                                      _selected.length == widget.sessions.length
                                  ? {}
                                  : widget.sessions
                                        .map((session) => session.id)
                                        .toSet();
                            }),
                      child: Text(
                        !_mayAdd || _selected.length == widget.sessions.length
                            ? 'Poništi odabir'
                            : 'Odaberi sve',
                      ),
                    ),
                  for (final session in widget.sessions)
                    CheckboxListTile(
                      value: _selected.contains(session.id),
                      title: Text(
                        locale.formatFullDate(session.completedAt!.toLocal()),
                      ),
                      subtitle: Text(
                        _original.contains(session.id)
                            ? 'Podijeljeno'
                            : '${session.exercises.length} vježbi',
                      ),
                      onChanged:
                          _busy || (!_mayAdd && !_original.contains(session.id))
                          ? null
                          : (value) => setState(() {
                              if (value == true) {
                                _selected.add(session.id);
                              } else {
                                _selected.remove(session.id);
                              }
                            }),
                    ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy
                ? null
                : widget.justFinished &&
                      !_attempted &&
                      _loaded &&
                      _targetCount == 1 &&
                      _original.isEmpty
                ? _keepPrivate
                : () => Navigator.pop(context),
            child: Text(
              widget.justFinished && !_attempted && _original.isEmpty
                  ? (_loaded && _targetCount == 1
                        ? 'Samo za mene'
                        : 'Ne dijeli sada')
                  : 'Zatvori',
            ),
          ),
          if (widget.justFinished && _original.isNotEmpty)
            TextButton(
              onPressed: _busy
                  ? null
                  : () {
                      setState(() => _selected.clear());
                      _apply();
                    },
              child: const Text('Prestani dijeliti s ovim trenerom'),
            ),
          FilledButton(
            onPressed:
                !_loaded ||
                    _busy ||
                    (!_mayAdd && _selected.difference(_original).isNotEmpty)
                ? null
                : _apply,
            child: Text(
              widget.justFinished && _mayAdd
                  ? 'Podijeli s trenerom'
                  : 'Spremi dijeljenje',
            ),
          ),
        ],
      ),
    );
  }
}
