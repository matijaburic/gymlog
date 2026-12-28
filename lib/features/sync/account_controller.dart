import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/backend.dart';
import '../workout/storage/workout_store.dart';
import '../workout/storage/workout_store_native.dart'
    if (dart.library.js_interop) '../workout/storage/workout_store_web.dart';
import 'sync_backend.dart';
import '../trainer/coaching_subject.dart';

final backendBootstrapProvider = Provider<BackendBootstrap>(
  (ref) => (configured: false, backend: null),
);

final scopedStoreFactoryProvider = Provider<SyncWorkoutStore Function(String)>(
  (ref) => createWorkoutStore,
);

final accountProvider = NotifierProvider<AccountController, AccountView>(
  AccountController.new,
);

final personalWorkoutAccessProvider = Provider<WorkoutAccess?>(
  (ref) => ref.watch(accountProvider.select((account) => account.access)),
);

final coachingWorkspaceProvider =
    NotifierProvider<CoachingWorkspaceController, CoachingWorkspace?>(
      CoachingWorkspaceController.new,
    );

typedef RetiredCoachingWrite = ({String uid, bool failed});

final retiredCoachingWritesProvider =
    NotifierProvider<RetiredCoachingWrites, Map<String, RetiredCoachingWrite>>(
      RetiredCoachingWrites.new,
    );

/// Status only, not client names or draft contents. Display is restricted
/// to the current actor, even after changing selected workspace.
class RetiredCoachingWrites
    extends Notifier<Map<String, RetiredCoachingWrite>> {
  @override
  Map<String, RetiredCoachingWrite> build() => const {};

  void mark(String key, String uid, {required bool failed}) {
    state = {...state, key: (uid: uid, failed: failed)};
  }

  void clear(String key) {
    if (!state.containsKey(key)) return;
    state = {...state}..remove(key);
  }
}

/// Selecting a client never changes the authenticated account. A revoked
/// workspace returns null, not the personal repository, until explicit return.
final workoutAccessProvider = Provider<WorkoutAccess?>((ref) {
  final personal = ref.watch(personalWorkoutAccessProvider);
  final workspace = ref.watch(coachingWorkspaceProvider);
  if (workspace == null) return personal;
  if (!identical(workspace.parent, personal)) return null;
  final access = workspace.access;
  return access == null || access.closed ? null : access;
});

enum AccountStatus {
  disabled,
  configurationError,
  initializing,
  signedOut,
  unverified,
  notAdmitted,
  authorized,
  offline,
  expired,
  permissionDenied,
  unavailable,
}

class AccountView {
  const AccountView(this.status, {this.email, this.access});

  final AccountStatus status;
  final String? email;
  final WorkoutAccess? access;
}

/// Each activation has a fresh identity, including a return to the same UID.
class WorkoutAccess {
  WorkoutAccess(
    this.store, {
    this.uid,
    this._isCurrent,
    this.coaching,
    this.scopedRemote,
    this.coachingKey,
  });

  final SyncWorkoutStore store;
  final String? uid;
  final CoachingSubject? coaching;
  final RemoteWorkouts? scopedRemote;
  final String? coachingKey;
  Future<bool> Function()? _coachingLocalDrain;
  void Function()? _coachingDrainCleanup;
  Future<bool>? _drainingLocal;
  bool _drainedLocal = false;

  /// Bound exclusively to the original local controller/store. No remote
  /// work is allowed and no data is displayed after this access closes.
  void bindCoachingLocalDrain(
    Future<bool> Function() drain,
    void Function() cleanup,
  ) {
    if (coaching == null || closed) return;
    _coachingLocalDrain = drain;
    _coachingDrainCleanup = cleanup;
  }

  Future<bool> finishCoachingLocalWrites() {
    if (_drainedLocal) return Future.value(true);
    return _drainingLocal ??= Future.microtask(() async {
      var safe = false;
      try {
        safe = await (_coachingLocalDrain?.call() ?? Future.value(true));
      } catch (_) {
        safe = false;
      } finally {
        _drainingLocal = null;
      }
      if (safe) {
        _drainedLocal = true;
        final cleanup = _coachingDrainCleanup;
        _coachingLocalDrain = null;
        _coachingDrainCleanup = null;
        try {
          cleanup?.call();
        } catch (_) {
          // Cleanup cannot undo a successfully committed local snapshot.
        }
      }
      return safe;
    });
  }

  bool _closed = false;
  final bool Function()? _isCurrent;
  bool get closed => _closed || !(_isCurrent?.call() ?? true);

  void check() {
    if (closed) throw const SyncCancelled();
  }
}

class CoachingDraftPending implements Exception {
  const CoachingDraftPending();
}

class CoachingWorkspace {
  const CoachingWorkspace(this.parent, this.subject, this.access);
  final WorkoutAccess parent;
  final CoachingSubject subject;
  final WorkoutAccess? access;
}

class CoachingWorkspaceController extends Notifier<CoachingWorkspace?> {
  WorkoutAccess? _live;
  final _retired = <String, WorkoutAccess>{};

  @override
  CoachingWorkspace? build() {
    ref.listen(accountProvider, (previous, next) {
      final current = state;
      if (current == null) return;
      if (!identical(current.parent, next.access)) {
        _retire(current.access);
        _live = null;
        state = null; // A different activation has its own personal workspace.
      } else if (next.status != AccountStatus.authorized) {
        revoke(current.access);
      }
    });
    ref.onDispose(() => _retire(_live));
    return null;
  }

  void _retire(WorkoutAccess? access) {
    if (access == null) return;
    access._closed = true;
    final key = access.coachingKey;
    if (key == null) return;
    _retired[key] = access;
    unawaited(_settleRetired(key, access));
  }

  Future<bool> _settleRetired(String key, WorkoutAccess access) async {
    // Defer provider notifications while an account listener retires access.
    await Future<void>.value();
    final uid = access.uid!;
    if (ref.mounted && identical(_retired[key], access)) {
      ref
          .read(retiredCoachingWritesProvider.notifier)
          .mark(key, uid, failed: false);
    }
    final safe = await access.finishCoachingLocalWrites();
    if (identical(_retired[key], access)) {
      if (safe) _retired.remove(key);
      if (ref.mounted) {
        final notice = ref.read(retiredCoachingWritesProvider.notifier);
        if (safe) {
          notice.clear(key);
        } else {
          notice.mark(key, uid, failed: true);
        }
      }
    }
    return safe;
  }

  Future<void> retryRetiredForCurrentAccount() async {
    final current = ref.read(personalWorkoutAccessProvider);
    final uid = current?.uid;
    if (uid == null ||
        current!.closed ||
        ref.read(accountProvider.notifier).source?.currentUid != uid) {
      return;
    }
    final pending = _retired.entries
        .where((entry) => entry.value.uid == uid)
        .toList();
    // Complete only original local writes. No permission to display the
    // retired draft or make any remote request is granted by this retry.
    await Future.wait(
      pending.map((entry) => _settleRetired(entry.key, entry.value)),
    );
  }

  WorkoutAccess? _effective(WorkoutAccess? personal) {
    final workspace = state;
    if (workspace == null) return personal;
    if (!identical(workspace.parent, personal)) return null;
    final access = workspace.access;
    return access == null || access.closed ? null : access;
  }

  /// Called only after the current editor has drained its writes.
  Future<void> open(String clientId, WorkoutAccess? expected) async {
    final parent = ref.read(personalWorkoutAccessProvider);
    final backend = ref.read(backendBootstrapProvider).backend;
    final source = backend?.accounts;
    void check() {
      if (!ref.mounted ||
          parent == null ||
          parent.closed ||
          parent.uid == null ||
          !identical(ref.read(personalWorkoutAccessProvider), parent) ||
          !identical(_effective(parent), expected) ||
          ref.read(accountProvider).status != AccountStatus.authorized ||
          source?.currentUid != parent.uid) {
        throw const SyncCancelled();
      }
    }

    check();
    if (source is! CoachingWorkspaceSource || backend == null) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    // The local key is deterministic before any remote lookup. Finish any
    // outstanding writes first; do not activate from a server authorization
    // obtained before an arbitrarily long local-storage wait.
    final key = CoachingSubject.storageKey(
      backend.environment,
      backend.project,
      parent!.uid!,
      clientId,
    );
    final retiring = _retired[key];
    if (retiring != null) {
      if (!await _settleRetired(key, retiring)) {
        throw const CoachingDraftPending();
      }
      check();
    }
    late final OpenCoachingSubject opened;
    try {
      opened = await (source as CoachingWorkspaceSource).openCoachingSubject(
        parent.uid!,
        clientId,
        check,
      );
    } on BackendFailure catch (error) {
      if (!ref.mounted) rethrow;
      final current = state;
      if (error.kind == BackendFailureKind.access &&
          current != null &&
          identical(current.parent, parent) &&
          identical(current.access, expected) &&
          current.subject.clientId == clientId) {
        revoke(expected);
      }
      rethrow;
    }
    check();
    final subject = opened.subject;
    if (subject.trainerUid != parent.uid || subject.clientId != clientId) {
      throw const FormatException('Unexpected coaching subject');
    }
    final old = state?.access;
    // Same-subject reopen just re-authorized server access. Do not swap or
    // dispose an already active controller for the same local namespace.
    if (old != null && old.coachingKey == key && !old.closed) return;
    final store = ref.read(scopedStoreFactoryProvider)(key);
    _retire(old);
    late final WorkoutAccess access;
    access = WorkoutAccess(
      store,
      uid: parent.uid,
      coaching: subject,
      scopedRemote: opened.remote,
      coachingKey: key,
      isCurrent: () =>
          ref.mounted &&
          !parent.closed &&
          identical(ref.read(personalWorkoutAccessProvider), parent) &&
          ref.read(accountProvider).status == AccountStatus.authorized &&
          identical(state?.access, access),
    );
    _live = access;
    state = CoachingWorkspace(parent, subject, access);
  }

  void returnPersonal(WorkoutAccess? expected) {
    if (!identical(
      _effective(ref.read(personalWorkoutAccessProvider)),
      expected,
    )) {
      return;
    }
    _retire(state?.access);
    _live = null;
    state = null;
  }

  void revoke(WorkoutAccess? expected) {
    final current = state;
    if (current == null || !identical(current.access, expected)) return;
    _retire(current.access);
    _live = null;
    state = CoachingWorkspace(current.parent, current.subject, null);
  }
}

class SyncCancelled implements Exception {
  const SyncCancelled();
}

String accountStorageKey(String environment, String project, String uid) =>
    jsonEncode([environment, project, uid]);

class AccountController extends Notifier<AccountView> {
  late final BackendBootstrap _bootstrap;
  late final SyncWorkoutStore Function(String) _storeForScope;
  AccountIdentity? _identity;
  bool _receivedIdentity = false;
  int _generation = 0;
  bool _permissionBlocked = false;
  bool _sessionBlocked = false;
  Future<void>? _checking;
  WorkoutAccess? _access;

  AccountSource? get source => _bootstrap.backend?.accounts;

  @override
  AccountView build() {
    _bootstrap = ref.read(backendBootstrapProvider);
    _storeForScope = ref.read(scopedStoreFactoryProvider);
    final source = this.source;
    if (source == null) {
      if (!_bootstrap.configured) {
        return const AccountView(AccountStatus.disabled);
      }
      // A failed bootstrap cannot authorize an account. The separate,
      // device-local scope is safe to open without an authenticated UID;
      // never reconstruct an account scope from cached admission or identity.
      final local = WorkoutAccess(_storeForScope('local-only'));
      _access = local;
      ref.onDispose(() => local._closed = true);
      return AccountView(AccountStatus.configurationError, access: local);
    }
    final subscription = source.watchIdentity().listen(
      _onIdentity,
      onError: (Object _) {
        if (!ref.mounted) return;
        ++_generation;
        _checking = null;
        _receivedIdentity = false;
        _hide(AccountStatus.unavailable);
      },
    );
    ref.onDispose(() {
      ++_generation;
      _access?._closed = true;
      unawaited(subscription.cancel());
    });
    return const AccountView(AccountStatus.initializing);
  }

  void _hide(AccountStatus status) {
    _access?._closed = true;
    _access = null;
    state = AccountView(status, email: _identity?.email);
  }

  void _onIdentity(AccountIdentity? identity) {
    if (!ref.mounted ||
        (_receivedIdentity && _identity?.uid == identity?.uid)) {
      return;
    }
    final expired = identity == null && _sessionBlocked;
    _receivedIdentity = true;
    ++_generation;
    _checking = null;
    _permissionBlocked = false;
    _sessionBlocked = false;
    _identity = identity;
    _hide(
      identity != null
          ? AccountStatus.initializing
          : expired
          ? AccountStatus.expired
          : AccountStatus.signedOut,
    );
    if (identity != null) unawaited(refresh());
  }

  void useLocalOnly() {
    if ((state.status != AccountStatus.signedOut &&
            state.status != AccountStatus.expired) ||
        source?.currentUid != null) {
      return;
    }
    _access ??= WorkoutAccess(
      _storeForScope('local-only'),
      isCurrent: () => source?.currentUid == null,
    );
    state = AccountView(AccountStatus.signedOut, access: _access);
  }

  Future<void> signOut(String? expectedUid) async {
    final session = source;
    if (session == null || session.currentUid != expectedUid) return;
    _sessionBlocked = false;
    await session.signOut();
  }

  Future<void> refresh({bool deliberate = false}) {
    final identity = _identity;
    final backend = _bootstrap.backend;
    if (identity == null || backend == null || _sessionBlocked) {
      return Future.value();
    }
    if (deliberate) _permissionBlocked = false;
    return _checking ??= _verify(backend, identity, _generation);
  }

  bool _current(String uid, int generation) =>
      ref.mounted && generation == _generation && source?.currentUid == uid;

  Future<void> _verify(
    SyncBackend backend,
    AccountIdentity cached,
    int generation,
  ) async {
    final uid = cached.uid;
    final key = accountStorageKey(backend.environment, backend.project, uid);
    final store = _access?.store ?? _storeForScope(key);
    var identity = cached;
    try {
      // Yield before completing so refresh can assign the coalesced future.
      await Future<void>.value();
      identity = await backend.accounts.refreshIdentity(uid);
      if (!_current(uid, generation)) return;
      _identity = identity;
      if (!identity.verified) {
        _hide(AccountStatus.unverified);
        await store.writeAdmission(false);
        return;
      }
      final admitted = await backend.accounts.fetchAdmission(uid);
      if (!_current(uid, generation)) return;
      if (!admitted) _hide(AccountStatus.notAdmitted);
      await store.writeAdmission(admitted && !_permissionBlocked);
      if (!_current(uid, generation) || !admitted) return;
      if (_permissionBlocked) {
        _hide(AccountStatus.permissionDenied);
      } else {
        _activate(AccountStatus.authorized, store, uid);
      }
    } on BackendFailure catch (error) {
      final current = _current(uid, generation);
      final sessionJustEnded =
          error.kind == BackendFailureKind.session &&
          ref.mounted &&
          generation == _generation &&
          source?.currentUid == null;
      if (!current && !sessionJustEnded) return;
      switch (error.kind) {
        case BackendFailureKind.session:
          _sessionBlocked = true;
          _hide(AccountStatus.expired);
          await _invalidateAdmission(store);
        case BackendFailureKind.access:
          _permissionBlocked = true;
          _hide(AccountStatus.permissionDenied);
          await _invalidateAdmission(store);
        case BackendFailureKind.network:
          if (_permissionBlocked) return;
          try {
            final trusted = identity.verified && await store.readAdmission();
            if (!_current(uid, generation)) return;
            if (trusted) {
              _activate(AccountStatus.offline, store, uid);
            } else {
              _hide(
                identity.verified
                    ? AccountStatus.offline
                    : AccountStatus.unverified,
              );
            }
          } catch (_) {
            if (_current(uid, generation)) _hide(AccountStatus.unavailable);
          }
        case BackendFailureKind.other:
          _hide(AccountStatus.unavailable);
      }
    } catch (_) {
      if (_current(uid, generation)) _hide(AccountStatus.unavailable);
    } finally {
      if (ref.mounted && generation == _generation) _checking = null;
    }
  }

  void _activate(AccountStatus status, SyncWorkoutStore store, String uid) {
    _access ??= WorkoutAccess(
      store,
      uid: uid,
      isCurrent: () => source?.currentUid == uid,
    );
    state = AccountView(status, email: _identity?.email, access: _access);
  }

  Future<void> _invalidateAdmission(SyncWorkoutStore store) async {
    try {
      await store.writeAdmission(false);
    } catch (_) {
      // The current activation has already been closed. A storage failure
      // must not restore it or restart synchronization.
    }
  }

  Future<void> onSyncAuthorizationFailure(
    WorkoutAccess access,
    BackendFailureKind failure,
  ) async {
    if (!ref.mounted || !identical(access, _access)) return;
    final generation = ++_generation;
    _checking = null;
    _sessionBlocked = failure == BackendFailureKind.session;
    _permissionBlocked = !_sessionBlocked;
    _hide(
      _sessionBlocked ? AccountStatus.expired : AccountStatus.permissionDenied,
    );
    await _invalidateAdmission(access.store);
    if (_current(access.uid!, generation)) await refresh();
  }
}
