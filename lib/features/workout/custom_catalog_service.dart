import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/backend.dart';
import '../sync/account_controller.dart';
import 'custom_catalog_store.dart';
import 'custom_exercise.dart';
import 'exercise.dart';
import 'workout_controller.dart';

class CustomCatalogSnapshot {
  const CustomCatalogSnapshot(this.exercises, {required this.canCreate});
  final List<Exercise> exercises;
  final bool canCreate;
}

class CustomCatalogService {
  CustomCatalogService(this.local, this.uid, this.remote, this.check);
  final CustomCatalogStore local;
  final String? uid;
  final CustomCatalogSource? remote;
  final void Function() check;

  Future<CustomCatalogSnapshot> load() async {
    check();
    if (uid == null) {
      final values = await local.read();
      check();
      return CustomCatalogSnapshot(values, canCreate: true);
    }
    final source = remote;
    if (source == null) {
      return const CustomCatalogSnapshot([], canCreate: false);
    }
    try {
      final confirmed = await source.readCustomCatalog(uid!, check);
      check();
      if (confirmed == null) {
        await local.store.writeAdmission(false);
        check();
        return const CustomCatalogSnapshot([], canCreate: false);
      }
      await local.remember(confirmed);
      check();
      await local.store.writeAdmission(true);
      check();
      // Immutable server catalog is authoritative. Never expose stale
      // local-only entries when the capability is disabled.
      return CustomCatalogSnapshot(confirmed, canCreate: true);
    } on BackendFailure catch (error) {
      check();
      if (error.kind != BackendFailureKind.network) {
        if (error.kind == BackendFailureKind.access) {
          await local.store.writeAdmission(false);
          check();
        }
        rethrow;
      }
      final admitted = await local.store.readAdmission();
      check();
      if (!admitted) return const CustomCatalogSnapshot([], canCreate: false);
      // Existing server-confirmed exercises remain usable offline, but
      // creating a new signed-in name requires an acknowledged transaction.
      final values = await local.read();
      check();
      return CustomCatalogSnapshot(values, canCreate: false);
    }
  }

  Future<Exercise> add(Exercise proposed) async {
    check();
    customExerciseKey(proposed);
    final source = remote;
    final Exercise confirmed;
    if (uid == null) {
      confirmed = proposed;
    } else {
      if (source == null) throw const BackendFailure(BackendFailureKind.access);
      confirmed = await source.createCustomExercise(uid!, proposed, check);
      check();
      if (confirmed.id != proposed.id ||
          customExerciseKey(confirmed) != customExerciseKey(proposed)) {
        throw const CustomExerciseConflict();
      }
    }
    await local.remember([confirmed]);
    check();
    if (uid != null) {
      await local.store.writeAdmission(true);
      check();
    }
    return confirmed;
  }
}

/// One private catalog per authenticated actor (even when logging a client).
/// The access identity is captured separately by the import dialog.
final customCatalogServiceProvider = Provider.autoDispose
    .family<CustomCatalogService, WorkoutAccess?>((ref, personal) {
      final bootstrap = ref.watch(backendBootstrapProvider);
      final backend = bootstrap.backend;
      final factory = ref.watch(scopedStoreFactoryProvider);
      void check() {
        if (!ref.mounted ||
            !identical(ref.read(personalWorkoutAccessProvider), personal) ||
            ref.read(accountTransitionProvider) != null ||
            (personal?.closed ?? false) ||
            (personal == null && bootstrap.configured) ||
            (personal?.uid != null &&
                backend?.accounts.currentUid != personal!.uid)) {
          throw const SyncCancelled();
        }
      }

      check();
      final uid = personal?.uid;
      final source = backend?.accounts;
      return CustomCatalogService(
        CustomCatalogStore(
          factory(
            customCatalogStorageKey(
              backend?.environment,
              backend?.project,
              uid,
            ),
          ),
          check: check,
        ),
        uid,
        source is CustomCatalogSource ? source as CustomCatalogSource : null,
        check,
      );
    });

final customCatalogSnapshotProvider = FutureProvider.autoDispose
    .family<CustomCatalogSnapshot, WorkoutAccess?>((ref, personal) async {
      if (ref.watch(accountTransitionProvider) != null ||
          !identical(ref.watch(personalWorkoutAccessProvider), personal) ||
          (personal == null &&
              ref.watch(backendBootstrapProvider).configured)) {
        return const CustomCatalogSnapshot([], canCreate: false);
      }
      // Recheck cloud access/capability after account status changes.
      ref.watch(accountProvider.select((account) => account.status));
      return ref.watch(customCatalogServiceProvider(personal)).load();
    });
