import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../sync/account_controller.dart';
import '../trainer/coaching_link.dart';
import '../workout/editor_profile.dart';
import '../workout/exercise.dart';
import '../workout/exercise_catalog.dart';
import '../workout/workout_controller.dart';
import '../workout/storage/workout_store.dart';
import 'linked_programs.dart';
import '../workout/workout_exercise_editor.dart';
import '../workout/workout_previous_result.dart';
import '../workout/workout_session.dart';
import '../workout/workout_draft.dart';
import 'linked_workouts.dart';
import 'linked_local_drains.dart';
import 'template_dialog.dart';

/// A trainer's custom exercise may not be in the client's private catalog.
/// Use the recorded plan's measurement dimensions only to select input
/// fields; never copy any target measurement into the actual draft.
EditorProfile linkedEditorProfile(
  WorkoutExercise exercise,
  WorkoutDraft draft,
  Iterable<Exercise> catalog,
) {
  final known = catalog.where((e) => e.id == exercise.exerciseId).firstOrNull;
  if (known != null) return EditorProfile(known.measurementProfile);
  final planned = draft.plannedTemplate?.exercises
      .where((e) => e.exerciseId == exercise.exerciseId)
      .firstOrNull;
  final sets = [...exercise.sets, ...?planned?.sets];
  bool any(bool Function(WorkoutSet) test) => sets.any(test);
  if (any(
    (s) =>
        s.carryKettlebellCount != null ||
        s.carryLaterality != null ||
        s.carryPosition != null,
  )) {
    return const EditorProfile(MeasurementProfile.loadedCarry);
  }
  if (any((s) => s.jumpHeightCm != null || s.boxHeightCm != null)) {
    return const EditorProfile(MeasurementProfile.plyometrics);
  }
  if (any((s) => s.assistanceKg != null || s.resistanceBand != null)) {
    return const EditorProfile(MeasurementProfile.bodyweight);
  }
  final timed = any((s) => s.durationSeconds != null),
      weighted = any((s) => s.weightKg != null),
      reps = any((s) => s.repetitions != null);
  if (!weighted &&
      (timed ||
          any(
            (s) =>
                s.cadenceRpm != null ||
                s.speedKmh != null ||
                s.distanceMeters != null,
          )) &&
      !reps) {
    return const EditorProfile(MeasurementProfile.cardio);
  }
  if (timed && weighted && !reps) {
    return const EditorProfile(MeasurementProfile.isometric);
  }
  if (timed) return const EditorProfile(MeasurementProfile.conditioning);
  return const EditorProfile(MeasurementProfile.strength);
}

class LinkedEditorScope {
  LinkedEditorScope(
    this.access,
    this.queue,
    this.lease, {
    this.freshPlan = false,
    this.previous = const [],
  });
  final WorkoutAccess access;
  final LinkedWorkoutQueue queue;
  final LinkedLocalLease lease;
  final bool freshPlan;
  final List<WorkoutSession> previous;
}

final _linkedEditorProvider = NotifierProvider.autoDispose
    .family<WorkoutController, WorkoutView, LinkedEditorScope>(
      (scope) => WorkoutController(
        scope.access,
        scope.queue.repository,
        true,
        scope.lease.bind,
        () => scope.lease.active,
      ),
    );

void refreshLinkedRecovery(WidgetRef ref, WorkoutAccess access) =>
    ref.invalidate(_linkedRecoveryProvider(access));

bool linkedEditorActive(WidgetRef ref, WorkoutAccess access) =>
    !access.closed &&
    identical(ref.read(personalWorkoutAccessProvider), access) &&
    identical(ref.read(workoutAccessProvider), access) &&
    ref.read(accountTransitionProvider) == null &&
    [
      AccountStatus.authorized,
      AccountStatus.offline,
    ].contains(ref.read(accountProvider).status);

String linkedStorageKey(WidgetRef ref, CoachingMembership member) {
  final backend = ref.read(backendBootstrapProvider).backend!;
  return linkedWorkoutKey(backend.environment, backend.project, member);
}

LinkedWorkoutQueue linkedQueue(WidgetRef ref, CoachingMembership member) {
  final backend = ref.read(backendBootstrapProvider).backend!;
  final factory = ref.read(scopedStoreFactoryProvider);
  return LinkedWorkoutQueue(
    member,
    factory(linkedWorkoutKey(backend.environment, backend.project, member)),
  );
}

LinkedWorkspaceIndex linkedIndex(WidgetRef ref, String uid) {
  final backend = ref.read(backendBootstrapProvider).backend!;
  final factory = ref.read(scopedStoreFactoryProvider);
  return LinkedWorkspaceIndex(
    factory(linkedWorkspaceIndexKey(backend.environment, backend.project, uid)),
    uid,
  );
}

Future<bool?> openLinkedWorkoutEditor(
  BuildContext context,
  LinkedEditorScope scope,
) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (_) => LinkedWorkoutEditor(scope: scope),
);

/// The ordinary compact exercise editor is reused with a captured actor-only
/// repository; accepted inputs autosave to its own draft even on disconnect.
class LinkedWorkoutEditor extends ConsumerStatefulWidget {
  const LinkedWorkoutEditor({super.key, required this.scope});
  final LinkedEditorScope scope;
  @override
  ConsumerState<LinkedWorkoutEditor> createState() =>
      _LinkedWorkoutEditorState();
}

class _LinkedWorkoutEditorState extends ConsumerState<LinkedWorkoutEditor>
    with WidgetsBindingObserver {
  bool _retired = false;
  bool _showReferences = true;
  bool _finishValidation = false;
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
    if (state != AppLifecycleState.resumed && mounted) {
      setState(() => _showReferences = false);
    }
  }

  bool get _active =>
      mounted &&
      !_retired &&
      widget.scope.lease.active &&
      linkedEditorActive(ref, widget.scope.access);

  Future<void> _finish(WorkoutController controller) async {
    if (!_active) return;
    await controller.finish();
    if (!mounted || !_active) return;
    final view = ref.read(_linkedEditorProvider(widget.scope));
    if (view.finished) {
      Navigator.pop(context, true);
    } else {
      setState(
        () => _finishValidation =
            view.draft?.canFinish == true && view.failure == null,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(workoutAccessProvider);
    final account = ref.watch(accountProvider);
    final transitioning = ref.watch(accountTransitionProvider) != null;
    _retired |=
        !identical(current, widget.scope.access) ||
        !widget.scope.lease.active ||
        widget.scope.access.closed ||
        ![
          AccountStatus.authorized,
          AccountStatus.offline,
        ].contains(account.status) ||
        transitioning;
    if (_retired) {
      return Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(title: const Text('Trening s trenerom')),
          body: const Center(
            child: Text(
              'Pristup je promijenjen. Unosi ostaju na tvom uređaju.',
            ),
          ),
        ),
      );
    }
    final provider = _linkedEditorProvider(widget.scope);
    final view = ref.watch(provider), controller = ref.read(provider.notifier);
    final draft = view.draft;
    // Foreign plan references are displayed only for this freshly authorized
    // session; offline/recovered editing displays own accepted actual inputs.
    _showReferences &=
        account.status == AccountStatus.authorized && widget.scope.freshPlan;
    final catalog = ref.watch(exerciseCatalogProvider);
    return Dialog.fullscreen(
      child: PopScope(
        canPop: !view.busy && !view.saving,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Trening s trenerom'),
            leading: IconButton(
              tooltip: 'Zatvori i zadrži trening',
              icon: const Icon(Icons.close),
              onPressed: view.busy || view.saving
                  ? null
                  : () => Navigator.pop(context, false),
            ),
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (view.loading) const LinearProgressIndicator(),
                    if (view.failure != null) ...[
                      const WorkoutValidationMessage(
                        'Unos nije potvrđen. Pokušaj ponovno.',
                      ),
                      TextButton(
                        onPressed: view.busy ? null : controller.retry,
                        child: const Text('Pokušaj ponovno'),
                      ),
                    ],
                    if (draft != null) ...[
                      const Text(
                        'Stvarni rezultati · upisuješ za dodijeljeni trening',
                      ),
                      if (!_showReferences)
                        const Text(
                          'Lokalni nastavak. Rezultati se šalju tek nakon potvrde pristupa.',
                        ),
                      for (final exercise in draft.session.exercises) ...[
                        if (_showReferences &&
                            draft.plannedTemplate?.exercises
                                    .where(
                                      (e) =>
                                          e.exerciseId == exercise.exerciseId,
                                    )
                                    .firstOrNull !=
                                null)
                          PlannedExerciseSummary(
                            exercise: draft.plannedTemplate!.exercises
                                .firstWhere(
                                  (e) => e.exerciseId == exercise.exerciseId,
                                ),
                          ),
                        WorkoutExerciseEditor(
                          key: ValueKey((
                            draft.session.id,
                            exercise.exerciseId,
                          )),
                          exercise: exercise,
                          profile: linkedEditorProfile(
                            exercise,
                            draft,
                            catalog,
                          ),
                          previousResult: _showReferences
                              ? previousExerciseResult(
                                  exercise.exerciseId,
                                  widget.scope.previous,
                                )
                              : null,
                          draft: draft,
                          view: view,
                          controller: controller,
                          onRemove: null,
                        ),
                      ],
                      if (_finishValidation)
                        const WorkoutValidationMessage(
                          'Trening je prevelik ili sadrži vrijednosti koje nije moguće sinkronizirati. Uredi unos i pokušaj ponovno.',
                        ),
                      FilledButton(
                        onPressed: view.writable
                            ? () => _finish(controller)
                            : null,
                        child: const Text('Završi trening'),
                      ),
                      TextButton(
                        onPressed: view.writable
                            ? () async {
                                final yes = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(
                                    title: const Text('Odbaciti ovaj trening?'),
                                    content: const Text(
                                      'Odbacuješ samo ovaj nedovršeni lokalni unos.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(c, false),
                                        child: const Text('Odustani'),
                                      ),
                                      FilledButton(
                                        onPressed: () => Navigator.pop(c, true),
                                        child: const Text('Odbaci'),
                                      ),
                                    ],
                                  ),
                                );
                                if (yes == true && _active) {
                                  await controller.discard(draft);
                                  if (context.mounted &&
                                      _active &&
                                      ref.read(provider).draft == null) {
                                    Navigator.pop(context, false);
                                  }
                                }
                              }
                            : null,
                        child: const Text('Odustani od treninga'),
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

final _linkedRecoveryProvider = FutureProvider.autoDispose
    .family<List<LinkedWorkoutQueue>, WorkoutAccess>((ref, access) async {
      final backend = ref.watch(backendBootstrapProvider).backend;
      if (backend == null ||
          access.uid == null ||
          access.closed ||
          !identical(ref.watch(workoutAccessProvider), access)) {
        return const [];
      }
      ref.watch(linkedLocalDrainsProvider);
      final drains = ref.read(linkedLocalDrainsProvider.notifier);
      final factory = ref.read(scopedStoreFactoryProvider);
      final index = LinkedWorkspaceIndex(
        factory(
          linkedWorkspaceIndexKey(
            backend.environment,
            backend.project,
            access.uid!,
          ),
        ),
        access.uid!,
      );
      final queues = <LinkedWorkoutQueue>[];
      for (final member in await index.read()) {
        access.check();
        if (drains.blocked(
          linkedWorkoutKey(backend.environment, backend.project, member),
        )) {
          continue;
        }
        final q = LinkedWorkoutQueue(
          member,
          factory(
            linkedWorkoutKey(backend.environment, backend.project, member),
          ),
        );
        if ((await q.resume()).draft != null ||
            (await q.records()).values.any(
              (r) =>
                  r.state == WorkoutSyncState.pending ||
                  r.state == WorkoutSyncState.conflict,
            )) {
          queues.add(q);
        }
      }
      access.check();
      return queues;
    });

/// Only activated account's already-started own drafts, never opens a new
/// assignment or loads foreign plan history from cache while offline.
class LinkedRecoveryPanel extends ConsumerWidget {
  const LinkedRecoveryPanel({super.key, required this.access});
  final WorkoutAccess access;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (access.closed || !identical(ref.watch(workoutAccessProvider), access)) {
      return const SizedBox.shrink();
    }
    final value = ref.watch(_linkedRecoveryProvider(access));
    final queues = value.asData?.value ?? const <LinkedWorkoutQueue>[];
    ref.watch(linkedLocalDrainsProvider);
    final drains = ref.read(linkedLocalDrainsProvider.notifier);
    final retired = drains.hasRetired(access);
    if (queues.isEmpty && !retired) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Lokalni treninzi s trenerom'),
            if (retired)
              const Text('Prethodni unos još nije sigurno spremljen.'),
            if (drains.hasFailure(access))
              TextButton(
                onPressed: () async {
                  await drains.retry(access);
                  if (context.mounted && linkedEditorActive(ref, access)) {
                    ref.invalidate(_linkedRecoveryProvider(access));
                  }
                },
                child: const Text('Ponovno spremi lokalni unos'),
              ),
            for (final (i, q) in queues.indexed) ...[
              TextButton(
                onPressed: () async {
                  if (!linkedEditorActive(ref, access)) return;
                  LinkedLocalLease? lease;
                  try {
                    lease = drains.acquire(
                      linkedStorageKey(ref, q.member),
                      access,
                    );
                    final draft = await q.resume();
                    if (!context.mounted || !linkedEditorActive(ref, access)) {
                      return;
                    }
                    if (draft.draft == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Nema nedovršenog treninga.'),
                        ),
                      );
                      return;
                    }
                    await openLinkedWorkoutEditor(
                      context,
                      LinkedEditorScope(access, q, lease),
                    );
                  } catch (_) {
                    if (context.mounted && linkedEditorActive(ref, access)) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Prethodni unos još nije sigurno spremljen.',
                          ),
                        ),
                      );
                    }
                  } finally {
                    if (lease != null) await drains.release(lease);
                    if (context.mounted && linkedEditorActive(ref, access)) {
                      ref.invalidate(_linkedRecoveryProvider(access));
                    }
                  }
                },
                child: Text('Nastavi trening ${i + 1}'),
              ),
              TextButton(
                onPressed:
                    ref.watch(accountProvider).status !=
                        AccountStatus.authorized
                    ? null
                    : () async {
                        if (!linkedEditorActive(ref, access) ||
                            drains.blocked(linkedStorageKey(ref, q.member))) {
                          return;
                        }
                        final source = ref
                            .read(backendBootstrapProvider)
                            .backend
                            ?.accounts;
                        if (source is! LinkedWorkoutSource ||
                            source is! LinkedProgramSource) {
                          return;
                        }
                        void check() {
                          if (!context.mounted ||
                              !linkedEditorActive(ref, access) ||
                              ref.read(accountProvider).status !=
                                  AccountStatus.authorized) {
                            throw const SyncCancelled();
                          }
                        }

                        try {
                          await q.syncPending(
                            source as LinkedProgramSource,
                            source as LinkedWorkoutSource,
                            check,
                          );
                          check();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Provjera sinkronizacije završena.',
                              ),
                            ),
                          );
                        } catch (_) {
                          if (context.mounted &&
                              linkedEditorActive(ref, access)) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Rezultati ostaju na uređaju. Provjeri pristup i pokušaj ponovno.',
                                ),
                              ),
                            );
                          }
                        }
                        if (context.mounted &&
                            linkedEditorActive(ref, access)) {
                          ref.invalidate(_linkedRecoveryProvider(access));
                        }
                      },
                child: const Text('Sinkroniziraj spremljene rezultate'),
              ),
              FutureBuilder<Map<String, StoredWorkout>>(
                future: q.records(),
                builder: (context, snapshot) {
                  if (!snapshot.hasData || !linkedEditorActive(ref, access)) {
                    return const SizedBox.shrink();
                  }
                  final values = snapshot.data!.values;
                  final conflicts = values
                      .where((r) => r.state == WorkoutSyncState.conflict)
                      .length;
                  final pending = values
                      .where((r) => r.state == WorkoutSyncState.pending)
                      .length;
                  return Text(
                    'Čeka sinkronizaciju: $pending · Sukobi: $conflicts',
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
