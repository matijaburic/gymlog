import '../../core/backend.dart';
import '../sync/account_controller.dart';
import '../sync/sync_backend.dart';
import '../workout/storage/workout_store.dart';
import 'health_record.dart';
import 'health_store.dart';

typedef HealthPage = ({
  List<({String id, HealthRecord? record})> records,
  Object? next,
});

abstract interface class RemoteHealthRecords {
  Future<bool> healthCapability(String uid, void Function() check);
  Future<HealthPage> healthPage(
    String uid,
    Object? cursor,
    void Function() check,
  );
  Future<UploadResult> uploadHealth(
    String uid,
    HealthRecord record,
    void Function() check,
  );
}

enum HealthSyncStatus { local, paused, synced, incomplete, offline }

class HealthSync {
  HealthSync(
    this.local,
    this.uid,
    this.remote, {
    required this.check,
    required this.onAuthorizationFailure,
  });
  final HealthStore local;
  final String uid;
  final RemoteHealthRecords remote;
  final void Function() check;
  final Future<void> Function(BackendFailureKind) onAuthorizationFailure;
  Future<HealthSyncStatus>? _running;

  Future<HealthSyncStatus> synchronize() =>
      _running ??= _run().whenComplete(() => _running = null);

  HealthRecord? _decodeLocal(String? payload, String id) {
    if (payload == null) return null;
    try {
      final record = HealthRecord.fromPayload(payload);
      return record.id == id ? record : null;
    } on FormatException {
      return null;
    }
  }

  Future<HealthSyncStatus> _run() async {
    try {
      check();
      if (!await remote.healthCapability(uid, check)) {
        return HealthSyncStatus.paused;
      }
      check();
      var rows = await local.store.readRecords();
      check();
      var invalid = false;
      for (final entry in rows.entries) {
        final row = entry.value;
        if (row.state != WorkoutSyncState.pending) continue;
        final record = _decodeLocal(row.payload, entry.key);
        if (record == null) {
          invalid = true;
          // Preserve malformed bytes; one invalid row must not starve
          // unrelated valid uploads or remote recovery.
          if (!await local.store.applyRecords({
            entry.key: (
              expected: row,
              next: (
                payload: row.payload,
                state: WorkoutSyncState.rejected,
                issue: 'health-local-invalid',
              ),
            ),
          })) {
            return HealthSyncStatus.incomplete;
          }
          check();
          continue;
        }
        final outcome = await remote.uploadHealth(uid, record, check);
        check();
        if (outcome == UploadResult.deferredSchema) {
          return HealthSyncStatus.paused;
        }
        final next = (
          payload: row.payload,
          state: outcome == UploadResult.confirmed
              ? WorkoutSyncState.confirmed
              : WorkoutSyncState.conflict,
          issue: outcome == UploadResult.confirmed ? null : 'health-conflict',
        );
        if (!await local.store.applyRecords({
          entry.key: (expected: row, next: next),
        })) {
          return HealthSyncStatus.incomplete;
        }
        check();
      }
      Object? cursor;
      do {
        final page = await remote.healthPage(uid, cursor, check);
        check();
        rows = await local.store.readRecords();
        check();
        final changes = <String, WorkoutChange>{};
        for (final remoteRow in page.records) {
          final current = rows[remoteRow.id];
          final record = remoteRow.record;
          if (record == null) {
            invalid = true;
            final next = (
              payload: current?.payload,
              state: current?.payload == null
                  ? WorkoutSyncState.rejected
                  : WorkoutSyncState.conflict,
              issue: 'health-invalid',
            );
            if (next != current) {
              changes[remoteRow.id] = (expected: current, next: next);
            }
            continue;
          }
          final payload = current?.payload;
          final localRecord = _decodeLocal(payload, remoteRow.id);
          final invalidLocal = payload != null && localRecord == null;
          if (invalidLocal) invalid = true;
          final matches =
              payload == null || localRecord?.equivalent(record) == true;
          final next = (
            payload: matches ? record.payload : payload,
            state: matches
                ? WorkoutSyncState.confirmed
                : WorkoutSyncState.conflict,
            issue: matches
                ? null
                : invalidLocal
                ? 'health-local-invalid'
                : 'health-conflict',
          );
          if (next != current) {
            changes[remoteRow.id] = (expected: current, next: next);
          }
        }
        check();
        if (changes.isNotEmpty && !await local.store.applyRecords(changes)) {
          return HealthSyncStatus.incomplete;
        }
        check();
        cursor = page.next;
      } while (cursor != null);
      final snapshot = await local.read();
      return invalid ||
              snapshot.invalid > 0 ||
              snapshot.conflicts > 0 ||
              snapshot.pending > 0
          ? HealthSyncStatus.incomplete
          : HealthSyncStatus.synced;
    } on BackendFailure catch (error) {
      if (error.kind == BackendFailureKind.session ||
          error.kind == BackendFailureKind.access) {
        await onAuthorizationFailure(error.kind);
        return HealthSyncStatus.incomplete;
      }
      return error.kind == BackendFailureKind.network
          ? HealthSyncStatus.offline
          : HealthSyncStatus.incomplete;
    } on SyncCancelled {
      return HealthSyncStatus.incomplete;
    } catch (_) {
      return HealthSyncStatus.incomplete;
    }
  }
}
