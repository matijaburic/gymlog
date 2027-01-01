import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/backend.dart';

import '../sync/account_controller.dart';
import '../sync/workout_sync.dart';
import '../trainer/trainer_panel.dart';
import '../workout/storage/workout_store.dart';
import '../workout/workout_controller.dart';
import '../workout/workout_repository.dart';
import 'training_program.dart';
import 'plan_sync.dart';

String programsKey(String environment, String project, String trainerUid) =>
    'programs-v1:${accountStorageKey(environment, project, trainerUid)}';
String assignmentsKey(
  String environment,
  String project,
  String trainerUid,
  String clientId,
) =>
    'assignments-v1:${jsonEncode([environment, project, trainerUid, clientId])}';

final programStoreProvider = Provider.autoDispose
    .family<ProgramStore, WorkoutAccess>((ref, access) {
      final selected = ref.watch(workoutAccessProvider);
      final parent = ref.watch(personalWorkoutAccessProvider);
      final backend = ref.watch(backendBootstrapProvider).backend;
      final subject = access.coaching;
      final uid = access.uid;
      final rosterRequest = (access: access, includeClients: false);
      if (subject == null) ref.watch(trainerRosterProvider(rosterRequest));
      void check() {
        access.check();
        final trainer = subject != null
            ? subject.trainerUid == uid
            : ref
                          .read(trainerRosterProvider(rosterRequest))
                          .asData
                          ?.value
                          .trainer ==
                      true &&
                  identical(access, parent);
        if (!ref.mounted ||
            uid == null ||
            backend == null ||
            !trainer ||
            !identical(access, selected) ||
            !identical(ref.read(workoutAccessProvider), access) ||
            !identical(parent, ref.read(personalWorkoutAccessProvider)) ||
            ref.read(accountTransitionProvider) != null) {
          throw const SyncCancelled();
        }
      }

      check();
      final factory = ref.read(scopedStoreFactoryProvider);
      final libraryKey = programsKey(
        backend!.environment,
        backend.project,
        uid!,
      );
      final clientKey = subject == null
          ? null
          : assignmentsKey(
              backend.environment,
              backend.project,
              uid,
              subject.clientId,
            );
      final library = factory(libraryKey);
      final client = clientKey == null ? null : factory(clientKey);
      final source = backend.accounts;
      final controller = ref.read(accountProvider.notifier);
      Future<void> authorizationFailed(BackendFailure error) async {
        if (!ref.mounted || access.closed) return;
        if (error is PlanAccountDenied ||
            error.kind == BackendFailureKind.session) {
          await controller.onSyncAuthorizationFailure(parent!, error.kind);
        } else if (subject != null) {
          ref.read(coachingWorkspaceProvider.notifier).revoke(access);
        }
        // A program-only role denial in personal space leaves unrelated
        // account history intact; the per-library denial marker blocks plans.
      }

      return ProgramStore(
        library,
        client,
        trainerUid: uid,
        clientId: subject?.clientId,
        check: check,
        librarySync: source is PlanCloudSource
            ? PlanSync(
                library,
                factory(planMirrorKey(libraryKey)),
                PlanScope(uid, PlanCollection.program),
                source as PlanCloudSource,
                check,
                authorizationFailed: authorizationFailed,
                canAttempt: () =>
                    ref.read(accountProvider).status ==
                    AccountStatus.authorized,
              )
            : null,
        clientSync: source is PlanCloudSource && client != null
            ? PlanSync(
                client,
                factory(planMirrorKey(clientKey!)),
                PlanScope(
                  uid,
                  PlanCollection.assignment,
                  clientId: subject!.clientId,
                ),
                source as PlanCloudSource,
                check,
                authorizationFailed: authorizationFailed,
                canAttempt: () =>
                    ref.read(accountProvider).status ==
                    AccountStatus.authorized,
              )
            : null,
      );
    });

final programLibraryProvider = FutureProvider.autoDispose
    .family<
      ({List<TrainingProgram> programs, List<AssignedProgram> assigned}),
      WorkoutAccess
    >((ref, access) async {
      final store = ref.watch(programStoreProvider(access));
      if (store.librarySync != null) {
        ref.listen(syncViewProvider, (previous, next) {
          final before = previous?.asData?.value;
          final after = next.asData?.value;
          if (before?.running == true &&
              after != null &&
              !after.running &&
              after.failure == null &&
              identical(after.access, access)) {
            ref.invalidateSelf();
          }
        });
      }
      return (
        programs: await store.programs(),
        assigned: await store.assignments(),
      );
    });

class ProgramStore {
  ProgramStore(
    this.library,
    this.client, {
    required this.trainerUid,
    required this.clientId,
    required this.check,
    this.librarySync,
    this.clientSync,
  });
  final PlanSync? librarySync;
  final PlanSync? clientSync;
  PlanSyncOutcome get libraryOutcome =>
      librarySync?.outcome ?? PlanSyncOutcome.localOnly;
  PlanSyncOutcome get clientOutcome =>
      clientSync?.outcome ?? PlanSyncOutcome.localOnly;
  final SyncWorkoutStore library;
  final SyncWorkoutStore? client;
  final String trainerUid;
  final String? clientId;
  final void Function() check;

  Map<String, Object?> _payload(StoredWorkout row) {
    if (row.state != WorkoutSyncState.local ||
        row.payload == null ||
        row.issue != null) {
      throw const FormatException('Invalid plan storage');
    }
    return jsonDecode(row.payload!) as Map<String, Object?>;
  }

  Future<List<TrainingProgram>> programs() async {
    check();
    await librarySync?.reconcile();
    check();
    await librarySync?.ensureLocalAccess();
    final rows = await library.readRecords();
    await librarySync?.ensureLocalAccess();
    check();
    final result = <TrainingProgram>[];
    for (final item in rows.entries) {
      final p = TrainingProgram.fromMap(_payload(item.value));
      if (p.id != item.key) {
        throw const FormatException('Wrong program ID');
      }
      result.add(p);
    }
    return result..sort((a, b) => a.name.compareTo(b.name));
  }

  Future<List<AssignedProgram>> assignments() async {
    check();
    if (client == null) return const [];
    await clientSync?.reconcile();
    check();
    await clientSync?.ensureLocalAccess();
    final rows = await client!.readRecords();
    await clientSync?.ensureLocalAccess();
    check();
    final result = <AssignedProgram>[];
    for (final item in rows.entries) {
      final p = AssignedProgram.fromMap(_payload(item.value));
      if (p.id != item.key ||
          p.trainerUid != trainerUid ||
          p.clientId != clientId) {
        throw const FormatException('Wrong assignment scope');
      }
      result.add(p);
    }
    return result;
  }

  Future<void> save(TrainingProgram next, {TrainingProgram? expected}) async {
    check();
    await librarySync?.ensureLocalAccess();
    final rows = await library.readRecords();
    await librarySync?.ensureLocalAccess();
    check();
    final old = rows[next.id];
    // Cloud restoration canonicalizes map keys; compare decoded model values.
    final stored = old == null ? null : TrainingProgram.fromMap(_payload(old));
    if (expected == null
        ? old != null
        : expected.id != next.id ||
              stored == null ||
              jsonEncode(stored.toMap()) != jsonEncode(expected.toMap())) {
      throw const StaleWorkout();
    }
    if (!await library.applyRecords({
      next.id: (
        expected: old,
        next: (
          payload: jsonEncode(next.toMap()),
          state: WorkoutSyncState.local,
          issue: null,
        ),
      ),
    })) {
      throw const StaleWorkout();
    }
    check();
  }

  Future<AssignedProgram> assign(TrainingProgram program) async {
    check();
    if (client == null || clientId == null) {
      throw const SyncCancelled();
    }
    await clientSync?.ensureLocalAccess();
    // Refuse stale drafts; assign an exact currently saved program snapshot.
    final saved = (await programs())
        .where((p) => p.id == program.id)
        .firstOrNull;
    if (saved == null ||
        jsonEncode(saved.toMap()) != jsonEncode(program.toMap())) {
      throw const StaleWorkout();
    }
    final assigned = AssignedProgram(
      id: newWorkoutId(),
      trainerUid: trainerUid,
      clientId: clientId!,
      program: TrainingProgram.fromMap(
        jsonDecode(jsonEncode(program.toMap())) as Map<String, Object?>,
      ),
      workoutIds: {for (final day in program.days) day.id: newWorkoutId()},
    );
    await clientSync?.ensureLocalAccess();
    check();
    if (!await client!.applyRecords({
      assigned.id: (
        expected: null,
        next: (
          payload: jsonEncode(assigned.toMap()),
          state: WorkoutSyncState.local,
          issue: null,
        ),
      ),
    })) {
      throw const StaleWorkout();
    }
    check();
    return assigned;
  }
}
