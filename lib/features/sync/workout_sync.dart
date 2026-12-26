import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/backend.dart';
import '../workout/storage/workout_store.dart';
import '../workout/workout_repository.dart';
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
    this.historyVersion = 0,
    this.access,
  });

  final RecoveryStatus recovery;
  final bool running;
  final BackendFailureKind? failure;
  final Map<String, WorkoutSyncState> records;
  final Set<String> deferredFractional;
  final Set<String> deferredAdvanced;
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
  final sync = WorkoutSync(
    access,
    backend,
    authorizationFailed: (kind) =>
        controller.onSyncAuthorizationFailure(access, kind),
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
          _records = await _access.store.readRecords();
          _check();
          _emit();
          await _uploadPending();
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

  Future<void> _uploadPending() async {
    final pending = _records.entries
        .where((entry) => entry.value.state == WorkoutSyncState.pending)
        .toList();
    for (final entry in pending) {
      _check();
      final row = entry.value;
      final uid = _access.uid!;
      final session = decodeLocalWorkout(row.payload!);
      late final Map<String, Object?> content;
      try {
        content = encodeWorkout(session, uid);
      } on FormatException {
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
      await _mark(entry.key, row, (
        payload: row.payload,
        state: status,
        issue: issue,
      ));
    }
  }

  Future<void> _mark(String id, StoredWorkout old, StoredWorkout next) async {
    _check();
    final applied = await _access.store.applyRecords({
      id: (expected: old, next: next),
    });
    _check();
    if (applied) {
      _records[id] = next;
    } else {
      _records = await _access.store.readRecords();
      _check();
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
        if (session == null) {
          next = (
            payload: old?.payload,
            state: old?.state == WorkoutSyncState.conflict
                ? WorkoutSyncState.conflict
                : WorkoutSyncState.rejected,
            issue: 'remote-invalid',
          );
        } else if (old?.state == WorkoutSyncState.conflict) {
          continue;
        } else if (old?.payload case final payload?) {
          final equivalent = equivalentWorkouts(
            decodeLocalWorkout(payload),
            session,
          );
          next = (
            payload: payload,
            state: equivalent
                ? WorkoutSyncState.confirmed
                : WorkoutSyncState.conflict,
            issue: equivalent ? null : 'different-content',
          );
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
      _records = await _access.store.readRecords();
    }
    throw const BackendFailure(BackendFailureKind.network);
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_views.close());
  }
}
