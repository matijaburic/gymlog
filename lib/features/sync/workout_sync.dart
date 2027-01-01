import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crypto/crypto.dart';

import '../../core/backend.dart';
import '../workout/storage/workout_store.dart';
import '../workout/workout_repository.dart';
import '../workout/workout_edit_intent.dart';
import '../workout/workout_session.dart';
import 'account_controller.dart';
import 'sync_backend.dart';
import 'workout_wire.dart';

enum RecoveryStatus { waiting, restoring, restored, incomplete }

class SyncView {
  const SyncView({
    this.recovery = RecoveryStatus.waiting,
    this.running = false,
    this.failure,
    this.records = const {},
    this.deferredFractional = const {},
    this.deferredAdvanced = const {},
    this.deletionConflicts = const {},
    this.historyVersion = 0,
    this.access,
  });

  final RecoveryStatus recovery;
  final bool running;
  final BackendFailureKind? failure;
  final Map<String, WorkoutSyncState> records;
  final Set<String> deferredFractional;
  final Set<String> deferredAdvanced;
  final Set<String> deletionConflicts;
  final int historyVersion;
  final WorkoutAccess? access;

  int count(WorkoutSyncState state) =>
      records.values.where((value) => value == state).length;
}

final workoutSyncProvider = Provider<WorkoutSync?>((ref) {
  final access = ref.watch(workoutAccessProvider);
  final backend = ref.watch(backendBootstrapProvider).backend;
  if (access == null || access.uid == null || backend == null) return null;
  final controller = ref.read(accountProvider.notifier);
  final subject = access.coaching;
  final remote = subject == null ? null : access.scopedRemote;
  if (subject != null && remote == null) return null;
  final scopedBackend = remote == null
      ? backend
      : (
          environment: backend.environment,
          project: backend.project,
          accounts: backend.accounts,
          workouts: remote,
        );
  final sync = WorkoutSync(
    access,
    scopedBackend,
    authorizationFailed: (kind) async {
      if (subject != null) {
        if (ref.mounted) {
          ref.read(coachingWorkspaceProvider.notifier).revoke(access);
        }
      } else {
        await controller.onSyncAuthorizationFailure(access, kind);
      }
    },
  );
  ref.onDispose(sync.dispose);
  unawaited(sync.request(reconcile: true));
  return sync;
});

final syncViewProvider = StreamProvider<SyncView>((ref) {
  final sync = ref.watch(workoutSyncProvider);
  if (sync == null) return Stream.value(const SyncView());
  return sync.watch();
});

class WorkoutSync {
  WorkoutSync(
    this._access,
    this._backend, {
    required this._authorizationFailed,
  });

  static const _cooldown = Duration(seconds: 30);

  final WorkoutAccess _access;
  final SyncBackend _backend;
  final Future<void> Function(BackendFailureKind) _authorizationFailed;
  final _views = StreamController<SyncView>.broadcast();
  final _jitter = Random();
  final _sinceStart = Stopwatch()..start();

  Map<String, StoredWorkout> _records = {};
  Future<void>? _running;
  Timer? _timer;
  Duration? _lastReconciliation;
  RecoveryStatus _recovery = RecoveryStatus.waiting;
  BackendFailureKind? _failure;
  int _failures = 0;
  int _historyVersion = 0;
  bool _requested = false;
  bool _reconcile = false;
  bool _foreground = true;
  bool _disposed = false;

  bool get _active =>
      !_disposed &&
      !_access.closed &&
      _backend.accounts.currentUid == _access.uid;

  SyncView get view => SyncView(
    recovery: _recovery,
    running: _running != null,
    failure: _failure,
    historyVersion: _historyVersion,
    access: _access,
    records: Map.unmodifiable(
      _records.map((id, row) => MapEntry(id, row.state)),
    ),
    deferredFractional: Set.unmodifiable({
      for (final entry in _records.entries)
        if (entry.value.state == WorkoutSyncState.pending &&
            entry.value.issue == 'fractional-rollout')
          entry.key,
    }),
    deletionConflicts: Set.unmodifiable({
      for (final entry in _records.entries)
        if (entry.value.issue == 'deletion-conflict' ||
            entry.value.issue == 'deletion-invalid')
          entry.key,
    }),
    deferredAdvanced: Set.unmodifiable({
      for (final entry in _records.entries)
        if (entry.value.state == WorkoutSyncState.pending &&
            entry.value.issue == 'advanced-rollout')
          entry.key,
    }),
  );

  Stream<SyncView> watch() => Stream.multi((listener) {
    final subscription = _views.stream.listen(
      listener.add,
      onDone: listener.close,
    );
    listener.onCancel = subscription.cancel;
    listener.add(view);
  });

  void _emit() {
    if (_active) _views.add(view);
  }

  void _check() {
    if (!_active) throw const SyncCancelled();
  }

  void setForeground(bool foreground) {
    _foreground = foreground;
    if (!foreground) {
      _timer?.cancel();
      _timer = null;
    }
  }

  Future<void> request({
    bool reconcile = false,
    bool deliberate = false,
    bool historyEntry = false,
  }) {
    if (!_active || !_foreground) return Future.value();
    final last = _lastReconciliation;
    final cooled = last == null || _sinceStart.elapsed - last >= _cooldown;
    if (historyEntry && !cooled) return Future.value();
    if (deliberate) {
      _timer?.cancel();
      _timer = null;
    }
    _requested = true;
    _reconcile |= reconcile && (deliberate || cooled);
    if (_timer != null) return Future.value();
    return _running ??= Future.microtask(_run);
  }

  Future<void> _run() async {
    try {
      while (_active && _foreground && _requested) {
        _requested = false;
        final reconcile = _reconcile;
        _reconcile = false;
        if (reconcile) {
          _lastReconciliation = _sinceStart.elapsed;
          _recovery = RecoveryStatus.restoring;
        }
        _failure = null;
        _emit();
        try {
          await _refreshRecords();
          _emit();
          await _uploadDeletions();
          await _uploadEdits();
          await _uploadPending(reconciling: reconcile);
          if (reconcile) {
            await _reconcileHistory();
            _recovery =
                _records.values.any((row) => row.issue == 'remote-invalid')
                ? RecoveryStatus.incomplete
                : RecoveryStatus.restored;
          }
          _failures = 0;
        } on SyncCancelled {
          return;
        } on BackendFailure catch (error) {
          _failure = error.kind;
          if (reconcile) _recovery = RecoveryStatus.incomplete;
          if (error.kind == BackendFailureKind.access ||
              error.kind == BackendFailureKind.session) {
            if (_active) await _authorizationFailed(error.kind);
          } else if (error.kind == BackendFailureKind.network) {
            _reconcile |= reconcile;
            _scheduleRetry();
          }
          return;
        } catch (_) {
          _failure = BackendFailureKind.other;
          if (reconcile) _recovery = RecoveryStatus.incomplete;
          return;
        }
      }
    } finally {
      _running = null;
      _emit();
    }
  }

  void _scheduleRetry() {
    if (!_foreground || !_active) return;
    final seconds = min(60, 2 << min(_failures++, 5));
    final delay = Duration(
      milliseconds: min(60000, seconds * 1000 + _jitter.nextInt(750)),
    );
    _timer = Timer(delay, () {
      _timer = null;
      unawaited(request());
    });
  }

  Future<void> _refreshRecords() async {
    final before = _records;
    final after = await _access.store.readRecords();
    _check();
    if ({...before.keys, ...after.keys}.any(
      (id) =>
          before[id]?.payload != after[id]?.payload ||
          (before[id]?.state.hidden ?? false) !=
              (after[id]?.state.hidden ?? false) ||
          (before[id]?.state == WorkoutSyncState.deletionPending) !=
              (after[id]?.state == WorkoutSyncState.deletionPending),
    )) {
      ++_historyVersion;
    }
    _records = after;
  }

  static const StoredWorkout _deleted = (
    payload: null,
    state: WorkoutSyncState.deleted,
    issue: null,
  );

  // The remote marker is authoritative for visibility and synchronization,
  // but does not prove that unconfirmed/conflicting local bytes were identical.
  // Keep only such uncertain payloads in terminal, hidden quarantine. A local
  // confirmed record or an explicitly requested, validated deletion may clear.
  StoredWorkout _acceptDeletion(String id, StoredWorkout? old) {
    if (old?.payload == null) return _deleted;
    if (old!.state == WorkoutSyncState.deletedQuarantined) return old;
    if (old.state == WorkoutSyncState.confirmed ||
        old.state == WorkoutSyncState.deletionPending) {
      try {
        decodeDeletionIntent(old.payload!, uid: _access.uid!, id: id);
        return _deleted;
      } catch (_) {
        // Preserve damaged bytes even when their ID is deleted remotely.
      }
    }
    return (
      payload: old.payload,
      state: WorkoutSyncState.deletedQuarantined,
      issue: 'deleted-quarantine',
    );
  }

  Future<void> _uploadDeletions() async {
    final pending = _records.entries
        .where((entry) => entry.value.state == WorkoutSyncState.deletionPending)
        .toList();
    for (final entry in pending) {
      _check();
      final row = entry.value;
      late final WorkoutSession session;
      try {
        if (row.payload == null) {
          throw const FormatException('Missing deletion intent');
        }
        session = decodeDeletionIntent(
          row.payload!,
          uid: _access.uid!,
          id: entry.key,
        );
      } catch (_) {
        // A corrupt intent is retained and isolated; never upload it or let
        // it block other valid deletions, uploads, or remote recovery.
        await _mark(entry.key, row, (
          payload: row.payload,
          state: WorkoutSyncState.deletionPending,
          issue: 'deletion-invalid',
        ));
        continue;
      }
      var attemptOpen = true;
      late final DeletionResult result;
      try {
        result = await _backend.workouts.deleteWorkout(
          _access.uid!,
          session,
          () {
            _check();
            if (!attemptOpen) throw const SyncCancelled();
          },
        );
      } finally {
        attemptOpen = false;
      }
      _check();
      final next = switch (result) {
        DeletionResult.confirmed => _deleted,
        DeletionResult.deferred => (
          payload: row.payload,
          state: WorkoutSyncState.deletionPending,
          issue: 'deletion-rollout',
        ),
        DeletionResult.conflict => (
          payload: row.payload,
          state: WorkoutSyncState.conflict,
          issue: 'deletion-conflict',
        ),
      };
      await _mark(entry.key, row, next);
      if (result == DeletionResult.conflict) {
        _requested = true;
        _reconcile = true;
      }
    }
  }

  Future<void> _uploadEdits() async {
    final pending = _records.entries
        .where((entry) => entry.value.state == WorkoutSyncState.editPending)
        .toList();
    final adapter = _backend.workouts;
    for (final entry in pending) {
      _check();
      final row = entry.value;
      late final WorkoutEditIntent intent;
      late final ({WorkoutSession base, WorkoutSession next}) versions;
      try {
        intent = WorkoutEditIntent.decode(
          jsonDecode(row.payload!) as Map<String, Object?>,
        );
        versions = intent.validate(_access.uid!, entry.key);
      } catch (_) {
        await _mark(entry.key, row, (
          payload: row.payload,
          state: WorkoutSyncState.editConflict,
          issue: 'local-invalid',
        ));
        continue;
      }
      if (adapter is! RemoteWorkoutEdits) continue;
      var attemptOpen = true;
      late final EditResult outcome;
      try {
        outcome = await (adapter as RemoteWorkoutEdits).editWorkout(
          _access.uid!,
          versions.base,
          versions.next,
          allowCreate: intent.allowCreate,
          check: () {
            _check();
            if (!attemptOpen) throw const SyncCancelled();
          },
        );
      } finally {
        attemptOpen = false;
      }
      _check();
      if (outcome.remote?.linkedAuthor != null) {
        await _applyPage([
          (id: entry.key, session: outcome.remote, deleted: false),
        ]);
        continue;
      }
      final StoredWorkout next = switch (outcome.kind) {
        EditResultKind.confirmed => (
          payload: intent.nextPayload,
          state: WorkoutSyncState.confirmed,
          issue: null,
        ),
        EditResultKind.deferred => (
          payload: row.payload,
          state: WorkoutSyncState.editPending,
          issue: 'edit-rollout',
        ),
        EditResultKind.conflict => (
          payload: intent.asConflict(outcome.remote).encode(),
          state: WorkoutSyncState.editConflict,
          issue: 'edit-conflict',
        ),
        EditResultKind.deleted => _acceptDeletion(entry.key, row),
      };
      await _mark(entry.key, row, next);
    }
  }

  Future<void> _uploadPending({required bool reconciling}) async {
    final pending = _records.entries
        .where((entry) => entry.value.state == WorkoutSyncState.pending)
        .toList();
    for (final entry in pending) {
      _check();
      final row = entry.value;
      final uid = _access.uid!;
      late final WorkoutSession session;
      late final Map<String, Object?> content;
      try {
        session = decodeLocalWorkout(row.payload!);
        if (session.id != entry.key ||
            session.editRevision != 0 ||
            session.originalWorkout != null) {
          throw const FormatException('Workout ID mismatch');
        }
        content = encodeWorkout(session, uid);
      } catch (_) {
        await _mark(entry.key, row, (
          payload: row.payload,
          state: WorkoutSyncState.rejected,
          issue: 'local-limits',
        ));
        continue;
      }
      var attemptOpen = true;
      late final UploadResult outcome;
      try {
        outcome = await _backend.workouts.upload(uid, session, content, () {
          _check();
          if (!attemptOpen) throw const SyncCancelled();
        });
      } finally {
        attemptOpen = false;
      }
      _check();
      final (status, issue) = switch (outcome) {
        UploadResult.confirmed => (WorkoutSyncState.confirmed, null),
        UploadResult.deleted => (WorkoutSyncState.deleted, null),
        UploadResult.deferredSchema => (
          WorkoutSyncState.pending,
          content['schemaVersion'] == advancedWorkoutSchema
              ? 'advanced-rollout'
              : 'fractional-rollout',
        ),
        UploadResult.conflict => (
          WorkoutSyncState.conflict,
          'different-content',
        ),
        UploadResult.invalidRemote => (
          WorkoutSyncState.rejected,
          'remote-invalid',
        ),
      };
      await _mark(
        entry.key,
        row,
        outcome == UploadResult.deleted
            ? _acceptDeletion(entry.key, row)
            : (payload: row.payload, state: status, issue: issue),
      );
      if (outcome == UploadResult.conflict && !reconciling) {
        // A retry can meet a valid edited descendant of its own lost-ack
        // upload. Fetch the authoritative page even for an upload-only sync.
        // Never repeat the original upload or write the remote descendant.
        _requested = true;
        _reconcile = true;
      }
    }
  }

  Future<void> _mark(String id, StoredWorkout old, StoredWorkout next) async {
    _check();
    final applied = await _access.store.applyRecords({
      id: (expected: old, next: next),
    });
    _check();
    if (applied) {
      if (old.payload != next.payload ||
          (old.state != next.state &&
              (old.state.hidden || next.state.hidden))) {
        ++_historyVersion;
      }
      _records[id] = next;
    } else {
      await _refreshRecords();
    }
    _emit();
  }

  Future<void> _reconcileHistory() async {
    Object? cursor;
    do {
      _check();
      final page = await _backend.workouts.page(_access.uid!, cursor, _check);
      _check();
      await _applyPage(page.workouts);
      cursor = page.next;
    } while (cursor != null && _foreground);
    if (cursor != null) {
      _reconcile = true;
      throw const BackendFailure(BackendFailureKind.network);
    }
  }

  Future<void> _applyPage(List<RemoteWorkout> workouts) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      _check();
      final changes = <String, WorkoutChange>{};
      for (final remote in workouts) {
        final old = _records[remote.id];
        final session = remote.session;
        final StoredWorkout next;
        if (remote.deleted) {
          next = _acceptDeletion(remote.id, old);
        } else if (session?.linkedAuthor case final author?) {
          // An immutable confirmed client result is the canonical winner even
          // when a legacy trainer device queued a competing edit or deletion.
          final subject = _access.coaching;
          if (subject == null ||
              author.trainerUid != _access.uid ||
              author.clientId != subject.clientId ||
              session!.id != remote.id) {
            throw const FormatException('Wrong linked result scope');
          }
          decodeLinkedWorkout(
            encodeLinkedWorkout(session),
            uid: author.trainerUid,
            clientId: author.clientId,
            id: remote.id,
          );
          final payload = jsonEncode(session.toMap());
          if (old != null && old.payload != payload) {
            // Store exact losing bytes and state in the same scope transaction.
            // The reserved non-workout key cannot enter any remote queue;
            // existing readers already hide local-invalid rejected rows.
            final losing = jsonEncode({
              'id': remote.id,
              'payload': old.payload,
              'state': old.state.name,
              'issue': old.issue,
            });
            final key =
                '@linked-conflict:${remote.id}:${sha256.convert(utf8.encode(losing))}';
            final retained = (
              payload: losing,
              state: WorkoutSyncState.rejected,
              issue: 'local-invalid',
            );
            final prior = _records[key];
            if (prior != null && prior != retained) {
              throw const FormatException('Quarantine conflict');
            }
            if (prior == null) changes[key] = (expected: null, next: retained);
          }
          next = (
            payload: payload,
            state: WorkoutSyncState.confirmed,
            issue: null,
          );
        } else if (old?.state.hidden ?? false) {
          // A stale page cannot resurrect a local pending or confirmed delete.
          continue;
        } else if (old?.state == WorkoutSyncState.editPending ||
            old?.state == WorkoutSyncState.editConflict) {
          // Only the checked remote edit transaction may settle an intent;
          // an arbitrary/retried page is not proof of a winning revision.
          continue;
        } else if (session == null) {
          next = (
            payload: old?.payload,
            state: old?.state == WorkoutSyncState.conflict
                ? WorkoutSyncState.conflict
                : WorkoutSyncState.rejected,
            issue: old?.issue == 'deletion-conflict'
                ? 'deletion-conflict'
                : 'remote-invalid',
          );
        } else if (old?.state == WorkoutSyncState.conflict) {
          // Ordinary upload retries have no revision response body. Narrowly
          // recover only a strictly valid edited descendant of the exact
          // retained unedited workout. Deletion/edit conflicts, corrupted
          // rows and genuinely divergent originals remain terminal.
          if (old?.issue != 'different-content' ||
              old?.payload == null ||
              session.editRevision <= 0) {
            continue;
          }
          try {
            final local = decodeDeletionIntent(
              old!.payload!,
              uid: _access.uid!,
              id: remote.id,
            );
            final verified = decodeWorkout(
              encodeWorkout(session, _access.uid!),
              uid: _access.uid!,
              id: remote.id,
            );
            if (local.editRevision != 0 ||
                !sameWorkoutLineage(local, verified)) {
              continue;
            }
            next = (
              payload: jsonEncode(verified.toMap()),
              state: WorkoutSyncState.confirmed,
              issue: null,
            );
          } catch (_) {
            continue;
          }
        } else if (old?.payload case final payload?) {
          WorkoutSession? local;
          var equivalent = false;
          var malformed = false;
          try {
            // Edited revisions must retain strict canonical lineage; an old
            // ordinary unedited legacy row keeps its existing lenient reader.
            local = decodeLocalWorkout(payload);
            if (local.id != remote.id || local.completedAt == null) {
              throw const FormatException('Invalid local workout envelope');
            }
            if (local.editRevision != 0 || session.editRevision != 0) {
              local = decodeDeletionIntent(
                payload,
                uid: _access.uid!,
                id: remote.id,
              );
            }
            equivalent = equivalentWorkouts(local, session);
          } catch (_) {
            // Preserve exact unreadable bytes without poisoning the page.
            malformed = true;
          }
          if (!malformed &&
              !equivalent &&
              local != null &&
              (local.editRevision > 0 || session.editRevision > 0)) {
            if (sameWorkoutLineage(local, session)) {
              if (session.editRevision < local.editRevision) continue;
              if (session.editRevision > local.editRevision) {
                // A server-accepted monotonic revision of this exact original.
                next = (
                  payload: jsonEncode(session.toMap()),
                  state: WorkoutSyncState.confirmed,
                  issue: null,
                );
                if (old != next) {
                  changes[remote.id] = (expected: old, next: next);
                }
                continue;
              }
            }
            // Divergent lineage or a conflicting same revision: retain both.
            next = (
              payload: WorkoutEditIntent(
                basePayload: payload,
                nextPayload: payload,
                allowCreate: false,
              ).asConflict(session).encode(),
              state: WorkoutSyncState.editConflict,
              issue: 'edit-conflict',
            );
          } else {
            next = (
              payload: payload,
              state: equivalent
                  ? WorkoutSyncState.confirmed
                  : WorkoutSyncState.conflict,
              issue: equivalent
                  ? null
                  : malformed
                  ? 'local-invalid'
                  : 'different-content',
            );
          }
        } else {
          next = (
            payload: jsonEncode(session.toMap()),
            state: WorkoutSyncState.confirmed,
            issue: null,
          );
        }
        if (old != next) changes[remote.id] = (expected: old, next: next);
      }
      if (changes.isEmpty) return;
      if (await _access.store.applyRecords(changes)) {
        _check();
        ++_historyVersion;
        _records.addAll(changes.map((id, change) => MapEntry(id, change.next)));
        _emit();
        return;
      }
      _check();
      await _refreshRecords();
    }
    throw const BackendFailure(BackendFailureKind.network);
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_views.close());
  }
}
