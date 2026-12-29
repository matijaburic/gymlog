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

  // A denial also invalidates a concurrent, earlier observation in this
  // activation so its delayed server result cannot restore offline admission.
  int _admissionEpoch = 0;
  bool _admissionWithdrawn = false;
  Future<void> _admissionWrites = Future.value();

  Future<void> _writeAdmission(bool value, int epoch) {
    final write = _admissionWrites.then((_) async {
      if (!value || epoch == _admissionEpoch) {
        if (value) check();
        await local.store.writeAdmission(value);
        if (value && epoch == _admissionEpoch) _admissionWithdrawn = false;
      }
    });
    // Order reads' acknowledgments and denials even when opening IndexedDB
    // transactions asynchronously. A failed write does not poison the queue.
    _admissionWrites = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return write;
  }

  Future<void> _withdrawAdmission() async {
    _admissionEpoch++;
    _admissionWithdrawn = true;
    // The local store is captured for this exact actor, even if the UI has
    // since switched accounts. Never preserve offline admission after denial.
    await _writeAdmission(false, _admissionEpoch);
    check();
  }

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
    final epoch = _admissionEpoch;
    try {
      final confirmed = await source.readCustomCatalog(uid!, check);
      if (confirmed == null) {
        await _withdrawAdmission();
        return const CustomCatalogSnapshot([], canCreate: false);
      }
      check();
      if (epoch != _admissionEpoch) {
        return const CustomCatalogSnapshot([], canCreate: false);
      }
      await local.remember(confirmed);
      check();
      if (epoch != _admissionEpoch) {
        return const CustomCatalogSnapshot([], canCreate: false);
      }
      await _writeAdmission(true, epoch);
      check();
      if (epoch != _admissionEpoch) {
        return const CustomCatalogSnapshot([], canCreate: false);
      }
      // Immutable server catalog is authoritative. Never expose stale
      // local-only entries when the capability is disabled.
      return CustomCatalogSnapshot(confirmed, canCreate: true);
    } on BackendFailure catch (error) {
      if (error.kind == BackendFailureKind.access) {
        await _withdrawAdmission();
        rethrow;
      }
      check();
      if (error.kind != BackendFailureKind.network) rethrow;
      if (epoch != _admissionEpoch) {
        return const CustomCatalogSnapshot([], canCreate: false);
      }
      await _admissionWrites;
      final admitted = await local.store.readAdmission();
      check();
      if (!admitted || _admissionWithdrawn || epoch != _admissionEpoch) {
        return const CustomCatalogSnapshot([], canCreate: false);
      }
      // Existing server-confirmed exercises remain usable offline, but
      // creating a new signed-in name requires an acknowledged transaction.
      final values = await local.read();
      check();
      return epoch == _admissionEpoch
          ? CustomCatalogSnapshot(values, canCreate: false)
          : const CustomCatalogSnapshot([], canCreate: false);
    }
  }

  Future<Exercise> add(Exercise proposed) async {
    check();
    customExerciseKey(proposed);
    final source = remote;
    final Exercise confirmed;
    final epoch = _admissionEpoch;
    if (uid == null) {
      confirmed = proposed;
    } else {
      if (source == null) throw const BackendFailure(BackendFailureKind.access);
      try {
        confirmed = await source.createCustomExercise(uid!, proposed, check);
      } on BackendFailure catch (error) {
        if (error.kind == BackendFailureKind.access) await _withdrawAdmission();
        rethrow;
      }
      check();
      if (epoch != _admissionEpoch) {
        throw const BackendFailure(BackendFailureKind.access);
      }
      if (confirmed.id != proposed.id ||
          customExerciseKey(confirmed) != customExerciseKey(proposed)) {
        throw const CustomExerciseConflict();
      }
    }
    await local.remember([confirmed]);
    check();
    if (uid != null) {
      if (epoch != _admissionEpoch) {
        throw const BackendFailure(BackendFailureKind.access);
      }
      await _writeAdmission(true, epoch);
      check();
      if (epoch != _admissionEpoch) {
        throw const BackendFailure(BackendFailureKind.access);
      }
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
