import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../sync/account_controller.dart';
import '../workout/workout_controller.dart';
import 'health_record.dart';
import 'health_store.dart';
import 'health_sync.dart';

final healthServiceProvider = Provider.autoDispose
    .family<HealthService, WorkoutAccess?>((ref, access) {
      final bootstrap = ref.watch(backendBootstrapProvider);
      final backend = bootstrap.backend;
      final factory = ref.watch(scopedStoreFactoryProvider);
      void check() {
        if (!ref.mounted ||
            !identical(ref.read(workoutAccessProvider), access) ||
            ref.read(accountTransitionProvider) != null ||
            (access?.closed ?? false) ||
            (access == null && bootstrap.configured) ||
            (access?.uid != null &&
                backend?.accounts.currentUid != access!.uid)) {
          throw const SyncCancelled();
        }
      }

      check();
      final subject = access?.coaching;
      final store = HealthStore(
        factory(
          subject != null
              ? 'health-v1:${subject.scopeKey(backend!.environment, backend.project)}'
              : healthStorageKey(
                  backend?.environment,
                  backend?.project,
                  access?.uid,
                ),
        ),
        signedIn: access?.uid != null,
        check: check,
      );
      final candidate = subject == null
          ? backend?.workouts
          : access?.scopedRemote;
      final account = ref.read(accountProvider.notifier);
      final sync = access?.uid != null && candidate is RemoteHealthRecords
          ? HealthSync(
              store,
              access!.uid!,
              candidate as RemoteHealthRecords,
              check: check,
              onAuthorizationFailure: (kind) async {
                if (subject != null) {
                  if (ref.mounted) {
                    ref.read(coachingWorkspaceProvider.notifier).revoke(access);
                  }
                } else {
                  await account.onSyncAuthorizationFailure(access, kind);
                }
              },
            )
          : null;
      return HealthService(store, sync);
    });

class HealthService {
  HealthService(this.local, this.sync);
  final HealthStore local;
  final HealthSync? sync;
  Future<HealthSnapshot> read() => local.read();
  Future<void> save(HealthRecord record) => local.save(record);
  Future<HealthSyncStatus> synchronize() =>
      sync?.synchronize() ??
      Future.value(
        local.signedIn ? HealthSyncStatus.paused : HealthSyncStatus.local,
      );
}
