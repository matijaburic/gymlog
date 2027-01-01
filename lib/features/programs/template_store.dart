import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../sync/account_controller.dart';
import '../sync/workout_sync.dart';
import '../workout/storage/workout_store.dart';
import '../workout/workout_controller.dart';
import 'workout_template.dart';
import 'plan_sync.dart';

String templateStorageKey(String? environment, String? project, String? uid) {
  if (uid == null) return 'templates-v1:local-only';
  if (environment == null || project == null) {
    throw const FormatException('Missing scope');
  }
  return 'templates-v1:${accountStorageKey(environment, project, uid)}';
}

/// The exact active workspace is captured for authorization; the storage
/// namespace belongs to its authenticated actor, not the selected client.
final templateStoreProvider = Provider.autoDispose
    .family<TemplateStore, WorkoutAccess?>((ref, access) {
      final bootstrap = ref.watch(backendBootstrapProvider);
      final personal = ref.watch(personalWorkoutAccessProvider);
      final active = ref.watch(workoutAccessProvider);
      void check() {
        if (!ref.mounted ||
            (access?.closed ?? false) ||
            !identical(ref.read(workoutAccessProvider), access) ||
            !identical(ref.read(personalWorkoutAccessProvider), personal) ||
            ref.read(accountTransitionProvider) != null ||
            (bootstrap.configured && access == null) ||
            !identical(access, active)) {
          throw const SyncCancelled();
        }
      }

      check();
      final backend = bootstrap.backend;
      final factory = ref.read(scopedStoreFactoryProvider);
      final key = templateStorageKey(
        backend?.environment,
        backend?.project,
        access?.uid,
      );
      final store = factory(key);
      final source = backend?.accounts;
      final uid = access?.uid;
      final controller = ref.read(accountProvider.notifier);
      final sync = uid != null && source is PlanCloudSource
          ? PlanSync(
              store,
              factory(planMirrorKey(key)),
              PlanScope(uid, PlanCollection.template),
              source as PlanCloudSource,
              check,
              authorizationFailed: (error) async {
                if (ref.mounted && personal != null && !personal.closed) {
                  await controller.onSyncAuthorizationFailure(
                    personal,
                    error.kind,
                  );
                }
              },
              canAttempt: () =>
                  ref.read(accountProvider).status == AccountStatus.authorized,
            )
          : null;
      return TemplateStore(store, check, sync: sync);
    });

final templatesProvider = FutureProvider.autoDispose
    .family<List<WorkoutTemplate>, WorkoutAccess?>((ref, access) async {
      final store = ref.watch(templateStoreProvider(access));
      if (store.sync != null) {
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
      return store.read();
    });

/// The original local namespace remains the draft-independent library.
/// An optional actor-bound sync mirrors plans without touching actual history.
class TemplateStore {
  TemplateStore(this.store, this.check, {this.sync});
  final PlanSync? sync;
  PlanSyncOutcome get syncOutcome => sync?.outcome ?? PlanSyncOutcome.localOnly;
  final SyncWorkoutStore store;
  final void Function() check;

  WorkoutTemplate _decode(String id, StoredWorkout row) {
    if (row.state != WorkoutSyncState.local ||
        row.payload == null ||
        row.issue != null) {
      throw const FormatException('Invalid template row');
    }
    final template = WorkoutTemplate.fromMap(
      jsonDecode(row.payload!) as Map<String, Object?>,
    );
    if (template.id != id) throw const FormatException('Wrong template ID');
    return template;
  }

  Future<List<WorkoutTemplate>> read() async {
    check();
    await sync?.reconcile();
    check();
    await sync?.ensureLocalAccess();
    final rows = await store.readRecords();
    await sync?.ensureLocalAccess();
    check();
    return [for (final entry in rows.entries) _decode(entry.key, entry.value)]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// A library selection is not an immutable assignment. Reject a stale,
  /// archived or missing entry before starting an actual workout.
  Future<void> requireCurrent(WorkoutTemplate expected) async {
    check();
    await sync?.ensureLocalAccess();
    final row = (await store.readRecords())[expected.id];
    await sync?.ensureLocalAccess();
    check();
    if (expected.archived ||
        row == null ||
        jsonEncode(_decode(expected.id, row).toMap()) !=
            jsonEncode(expected.toMap())) {
      throw const StaleWorkout();
    }
  }

  Future<void> save(WorkoutTemplate next, {WorkoutTemplate? expected}) async {
    check();
    if (expected != null && expected.id != next.id) throw const StaleWorkout();
    await sync?.ensureLocalAccess();
    final rows = await store.readRecords();
    await sync?.ensureLocalAccess();
    check();
    final old = rows[next.id];
    if (expected == null
        ? old != null
        : old == null ||
              jsonEncode(_decode(next.id, old).toMap()) !=
                  jsonEncode(expected.toMap())) {
      throw const StaleWorkout();
    }
    final change = (
      expected: old,
      next: (
        payload: jsonEncode(next.toMap()),
        state: WorkoutSyncState.local,
        issue: null as String?,
      ),
    );
    if (!await store.applyRecords({next.id: change})) {
      throw const StaleWorkout();
    }
    check();
  }
}
