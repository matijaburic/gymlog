import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../sync/account_controller.dart';

/// Retains the captured actor-only local writer independently of the editor
/// route and its auto-disposed provider. Never stores or exposes draft content.
class LinkedLocalLease {
  LinkedLocalLease(this.key, this.access, this.environment, this.project);
  final String key;
  final WorkoutAccess access;
  final String environment, project;
  bool retired = false;
  bool failed = false;
  bool _released = false;
  final _boundOrReleased = Completer<void>();
  Future<bool> Function()? _drain;
  Future<bool>? _settling;

  bool get active => !retired && !access.closed;

  void bind(Future<bool> Function() drain) {
    if (_drain != null) throw StateError('Linked writer already bound');
    _drain = drain;
    if (!_boundOrReleased.isCompleted) _boundOrReleased.complete();
  }

  void release() {
    _released = true;
    retired = true;
    if (!_boundOrReleased.isCompleted) _boundOrReleased.complete();
  }

  Future<bool> settle() {
    retired = true;
    return _settling ??= Future.microtask(() async {
      try {
        // If retirement occurred during q.start, preserve the namespace until
        // either the controller binds or that original operation releases it.
        await _boundOrReleased.future;
        final drain = _drain;
        final safe = drain == null ? _released : await drain();
        failed = !safe;
        return safe;
      } catch (_) {
        failed = true;
        return false;
      } finally {
        _settling = null;
      }
    });
  }
}

final linkedLocalDrainsProvider = NotifierProvider<LinkedLocalDrains, int>(
  LinkedLocalDrains.new,
);

class LinkedLocalDrains extends Notifier<int> {
  final _leases = <String, LinkedLocalLease>{};

  @override
  int build() {
    ref.listen(accountProvider, (_, next) {
      for (final lease in _leases.values.toList()) {
        if (!identical(next.access, lease.access) ||
            ![
              AccountStatus.authorized,
              AccountStatus.offline,
            ].contains(next.status)) {
          unawaited(_settle(lease));
        }
      }
    });
    return 0;
  }

  bool _current(WorkoutAccess access) =>
      ref.mounted &&
      !access.closed &&
      access.uid != null &&
      identical(ref.read(personalWorkoutAccessProvider), access) &&
      identical(ref.read(workoutAccessProvider), access) &&
      [
        AccountStatus.authorized,
        AccountStatus.offline,
      ].contains(ref.read(accountProvider).status);

  LinkedLocalLease acquire(String key, WorkoutAccess access) {
    if (!_current(access) || _leases.containsKey(key)) {
      throw const CoachingDraftPending();
    }
    final backend = ref.read(backendBootstrapProvider).backend;
    if (backend == null) throw const CoachingDraftPending();
    final lease = LinkedLocalLease(
      key,
      access,
      backend.environment,
      backend.project,
    );
    _leases[key] = lease;
    return lease;
  }

  bool blocked(String key) => _leases.containsKey(key);

  bool _sameActor(LinkedLocalLease lease, WorkoutAccess access) {
    final backend = ref.read(backendBootstrapProvider).backend;
    return lease.access.uid == access.uid &&
        backend?.environment == lease.environment &&
        backend?.project == lease.project;
  }

  bool hasRetired(WorkoutAccess access) =>
      _current(access) &&
      _leases.values.any((l) => l.retired && _sameActor(l, access));

  bool hasFailure(WorkoutAccess access) =>
      _current(access) &&
      _leases.values.any((l) => l.retired && l.failed && _sameActor(l, access));

  Future<void> _settle(LinkedLocalLease lease) async {
    lease.retired = true;
    await Future<void>.value();
    if (ref.mounted && identical(_leases[lease.key], lease)) state++;
    final safe = await lease.settle();
    if (identical(_leases[lease.key], lease)) {
      if (safe) _leases.remove(lease.key);
      if (ref.mounted) state++;
    }
  }

  Future<void> release(LinkedLocalLease lease) {
    lease.release();
    // An already retired successful lease must not affect a newer writer.
    if (!identical(_leases[lease.key], lease)) return Future.value();
    return _settle(lease);
  }

  Future<void> retry(WorkoutAccess access) async {
    if (!_current(access)) return;
    final own = _leases.values
        .where((l) => l.retired && l.failed && _sameActor(l, access))
        .toList();
    for (final lease in own) {
      if (!_current(access)) return;
      await _settle(lease);
    }
  }
}
