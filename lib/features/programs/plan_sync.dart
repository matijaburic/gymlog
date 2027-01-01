import 'dart:convert';

import '../../core/backend.dart';
import '../workout/storage/workout_store.dart';
import '../workout/workout_repository.dart';
import 'training_program.dart';
import 'workout_template.dart';

enum PlanCollection { template, program, assignment }

enum PlanSyncOutcome { localOnly, confirmed, pending, conflict }

const _maxPayloadBytes = 180000;
const maxPlanRows = 1000;
const maxPlanRevision = 9007199254740991;
final _recordId = RegExp(r'^[0-9a-f]{32}$');

/// The caller binds this route to the current authenticated actor and, only
/// for assignments, the exact selected coaching subject. A payload cannot
/// select the Firestore destination.
class PlanScope {
  PlanScope(this.ownerUid, this.kind, {this.clientId}) {
    if (ownerUid.isEmpty ||
        (kind == PlanCollection.assignment
            ? !_recordId.hasMatch(clientId ?? '')
            : clientId != null)) {
      throw const FormatException('Invalid plan scope');
    }
  }

  final String ownerUid;
  final PlanCollection kind;
  final String? clientId;
}

typedef CloudPlan = ({String id, int revision, String payload});

/// Null read means the rollout capability is disabled. A failed CAS must
/// never be retried against a newer remote base without reconciliation.
abstract interface class PlanCloudSource {
  Future<List<CloudPlan>?> readPlans(PlanScope scope, void Function() check);
  Future<CloudPlan> writePlan(
    PlanScope scope, {
    required CloudPlan? expected,
    required String id,
    required String payload,
    required void Function() check,
  });
}

/// Rollout being disabled is not an authoritative access denial.
class CloudPlanDisabled implements Exception {
  const CloudPlanDisabled();
}

class PlanAccessBlocked extends BackendFailure {
  const PlanAccessBlocked() : super(BackendFailureKind.access);
}

class PlanAccountDenied extends BackendFailure {
  const PlanAccountDenied() : super(BackendFailureKind.access);
}

class CloudPlanConflict implements Exception {
  const CloudPlanConflict();
}

/// Compare semantic JSON, rather than encoded key order or int/double
/// spelling across native and JavaScript. No measurement is rounded.
Object? _canonical(Object? value) {
  if (value is Map<String, Object?>) {
    final keys = value.keys.toList()..sort();
    return {for (final key in keys) key: _canonical(value[key])};
  }
  if (value is List) return value.map(_canonical).toList();
  if (value is num &&
      value.isFinite &&
      value == value.roundToDouble() &&
      value.abs() <= maxPlanRevision) {
    return value.toInt();
  }
  return value;
}

/// Only known model envelopes may be restored or uploaded. The byte limit
/// leaves headroom below Firestore's document limit; oversized legacy local
/// plans remain intact and visible, never silently truncated.
String canonicalPlanPayload(PlanScope scope, String id, String payload) {
  if (!_recordId.hasMatch(id) ||
      utf8.encode(payload).length > _maxPayloadBytes) {
    throw const FormatException('Invalid cloud plan size or ID');
  }
  final decoded = jsonDecode(payload);
  if (decoded is! Map<String, Object?> || decoded['id'] != id) {
    throw const FormatException('Wrong plan identity');
  }
  late final Map<String, Object?> normalized;
  switch (scope.kind) {
    case PlanCollection.template:
      normalized = WorkoutTemplate.fromMap(decoded).toMap();
    case PlanCollection.program:
      normalized = TrainingProgram.fromMap(decoded).toMap();
    case PlanCollection.assignment:
      final assignment = AssignedProgram.fromMap(decoded);
      if (assignment.trainerUid != scope.ownerUid ||
          assignment.clientId != scope.clientId ||
          assignment.workoutIds.values.any((id) => !_recordId.hasMatch(id))) {
        throw const FormatException('Wrong coaching assignment');
      }
      normalized = assignment.toMap();
  }
  final canonical = jsonEncode(_canonical(normalized));
  if (canonical != jsonEncode(_canonical(decoded))) {
    throw const FormatException('Unknown or lossy plan fields');
  }
  return canonical;
}

CloudPlan checkedCloudPlan(PlanScope scope, CloudPlan record) {
  if (record.revision < 1 ||
      record.revision > maxPlanRevision ||
      (scope.kind == PlanCollection.assignment && record.revision != 1)) {
    throw const FormatException('Invalid cloud plan revision');
  }
  return (
    id: record.id,
    revision: record.revision,
    payload: canonicalPlanPayload(scope, record.id, record.payload),
  );
}

/// Preserve the original v1 local library exactly, even for an older app.
/// The separate mirror keeps the last confirmed remote value and revision.
/// A crash between either CAS write and mirror acknowledgment is recoverable:
/// equal values reconcile idempotently; divergent values never overwrite.
/// No cloud document is deleted, nor is a local plan ever pruned.
class PlanSync {
  PlanSync(
    this.local,
    this.mirror,
    this.scope,
    this.source,
    this.check, {
    this.canAttempt,
    this.authorizationFailed,
  });

  final bool Function()? canAttempt;
  final Future<void> Function(BackendFailure)? authorizationFailed;

  // Reserved metadata row cannot collide with a valid plan ID. Existing
  // mirror/local plan bytes are kept unchanged. A unique denial token avoids
  // clearing a newer denial with an earlier successful request.
  static const _denialKey = '@authorization';
  bool _denied = false;

  bool _isDenied(StoredWorkout? row) =>
      row != null &&
      (row.payload != 'allowed' ||
          row.state != WorkoutSyncState.local ||
          row.issue != null);

  Future<void> ensureLocalAccess() async {
    check();
    final marker = (await mirror.readRecords())[_denialKey];
    check();
    if (_denied || _isDenied(marker)) {
      throw const PlanAccessBlocked();
    }
  }

  Future<void> _recordDenial() async {
    _denied = true;
    final token = _row('denied:${newWorkoutId()}');
    for (var attempt = 0; attempt < 3; attempt++) {
      final old = (await mirror.readRecords())[_denialKey];
      if (await mirror.applyRecords({
        _denialKey: (expected: old, next: token),
      })) {
        return;
      }
    }
    throw StateError('Plan denial could not be persisted');
  }

  Future<PlanSyncOutcome> _fallback(PlanSyncOutcome next) async {
    await ensureLocalAccess();
    return outcome = next;
  }

  final SyncWorkoutStore local;
  final SyncWorkoutStore mirror;
  final PlanScope scope;
  final PlanCloudSource source;
  final void Function() check;

  Future<PlanSyncOutcome>? _running;
  PlanSyncOutcome outcome = PlanSyncOutcome.pending;

  Future<PlanSyncOutcome> reconcile() {
    check();
    return _running ??= _run().whenComplete(() => _running = null);
  }

  String _localPayload(String id, StoredWorkout row) {
    if (row.state != WorkoutSyncState.local ||
        row.payload == null ||
        row.issue != null) {
      throw const FormatException('Invalid local plan row');
    }
    return canonicalPlanPayload(scope, id, row.payload!);
  }

  CloudPlan _base(String id, StoredWorkout row) {
    if (row.state != WorkoutSyncState.local ||
        row.payload == null ||
        row.issue != null) {
      throw const FormatException('Invalid plan mirror row');
    }
    final map = jsonDecode(row.payload!);
    if (map is! Map<String, Object?> ||
        map.length != 2 ||
        map['revision'] is! int ||
        map['payload'] is! String) {
      throw const FormatException('Invalid plan mirror');
    }
    return checkedCloudPlan(scope, (
      id: id,
      revision: map['revision']! as int,
      payload: map['payload']! as String,
    ));
  }

  StoredWorkout _row(String payload) =>
      (payload: payload, state: WorkoutSyncState.local, issue: null);

  Future<bool> _ack(CloudPlan value, StoredWorkout? old) async {
    check();
    final ok = await mirror.applyRecords({
      value.id: (
        expected: old,
        next: _row(
          jsonEncode({'revision': value.revision, 'payload': value.payload}),
        ),
      ),
    });
    check();
    return ok;
  }

  Future<bool> _restore(CloudPlan value, StoredWorkout? old) async {
    check();
    final ok = await local.applyRecords({
      value.id: (expected: old, next: _row(value.payload)),
    });
    check();
    return ok;
  }

  Future<PlanSyncOutcome> _run() async {
    try {
      final marker = (await mirror.readRecords())[_denialKey];
      check();
      if (canAttempt?.call() == false) {
        return await _fallback(PlanSyncOutcome.pending);
      }
      final remoteRows = await source.readPlans(scope, check);
      check();
      if (remoteRows == null) return await _fallback(PlanSyncOutcome.localOnly);
      // Only a successful authoritative read of this exact collection may
      // clear a previous denial. Disabled rollout or offline never clears it.
      if (_isDenied(marker)) {
        if (!await mirror.applyRecords({
          _denialKey: (expected: marker, next: _row('allowed')),
        })) {
          throw const PlanAccessBlocked();
        }
      }
      _denied = false;
      await ensureLocalAccess();
      final remote = <String, CloudPlan>{};
      for (final record in remoteRows) {
        final valid = checkedCloudPlan(scope, record);
        if (remote.containsKey(valid.id)) {
          throw const FormatException('Duplicate cloud plan ID');
        }
        remote[valid.id] = valid;
      }
      final locals = await local.readRecords();
      check();
      final mirrors = Map<String, StoredWorkout>.of(await mirror.readRecords())
        ..remove(_denialKey);
      check();
      final ids = {...remote.keys, ...locals.keys, ...mirrors.keys};
      if (ids.length > maxPlanRows) {
        throw const FormatException('Plan limit exceeded');
      }
      final reconciled = Map<String, StoredWorkout>.of(locals);
      var conflicted = false;
      var pending = false;
      for (final id in ids) {
        check();
        final row = locals[id];
        final mirrorRow = mirrors[id];
        final server = remote[id];
        final base = mirrorRow == null ? null : _base(id, mirrorRow);
        final payload = row == null ? null : _localPayload(id, row);
        // Missing/rolled-back remote versions cannot be mistaken for a new
        // document. The original data remains in both independent namespaces.
        if (base != null &&
            (server == null ||
                server.revision < base.revision ||
                (server.revision == base.revision &&
                    server.payload != base.payload))) {
          conflicted = true;
          continue;
        }
        if (server != null && payload == server.payload) {
          if (base != server && !await _ack(server, mirrorRow)) pending = true;
          continue;
        }
        if (server != null &&
            (row == null || (base != null && payload == base.payload))) {
          if (scope.kind == PlanCollection.assignment &&
              base != null &&
              server != base) {
            conflicted = true;
            continue;
          }
          if (!await _restore(server, row)) {
            pending = true;
            continue;
          }
          reconciled[id] = _row(server.payload);
          if (!await _ack(server, mirrorRow)) pending = true;
          continue;
        }
        if (payload == null ||
            (server != null &&
                (base == null ||
                    server != base ||
                    scope.kind == PlanCollection.assignment))) {
          conflicted = true;
          continue;
        }
        try {
          // A CAS at the server uses the exact previous revision and value.
          // Concurrent local edits made during the request stay local;
          // acknowledging only the submitted value will make them pending
          // against this correct base on the next reconciliation.
          check();
          if ((await local.readRecords())[id] != row) {
            pending = true;
            continue;
          }
          check();
          await ensureLocalAccess();
          final saved = checkedCloudPlan(
            scope,
            await source.writePlan(
              scope,
              expected: server,
              id: id,
              payload: payload,
              check: check,
            ),
          );
          check();
          if (saved.id != id ||
              saved.payload != payload ||
              saved.revision != (server?.revision ?? 0) + 1) {
            throw const CloudPlanConflict();
          }
          if (!await _ack(saved, mirrorRow) ||
              (await local.readRecords())[id] != row) {
            pending = true;
          }
          check();
        } on CloudPlanConflict {
          conflicted = true;
        }
      }
      check();
      if (!matchesWorkoutSnapshot(await local.readRecords(), reconciled)) {
        pending = true;
      }
      check();
      await ensureLocalAccess();
      return outcome = conflicted
          ? PlanSyncOutcome.conflict
          : pending
          ? PlanSyncOutcome.pending
          : PlanSyncOutcome.confirmed;
    } on PlanAccessBlocked {
      rethrow;
    } on BackendFailure catch (error) {
      check();
      if (error.kind == BackendFailureKind.access ||
          error.kind == BackendFailureKind.session) {
        try {
          await _recordDenial();
        } finally {
          await authorizationFailed?.call(error);
        }
        rethrow;
      }
      return await _fallback(PlanSyncOutcome.pending);
    } on CloudPlanDisabled {
      return await _fallback(PlanSyncOutcome.localOnly);
    } on FormatException {
      check();
      return await _fallback(PlanSyncOutcome.conflict);
    } catch (_) {
      // Re-check the activation before offering any local fallback; a stale
      // account or coaching subject must not continue displaying data.
      check();
      return await _fallback(PlanSyncOutcome.pending);
    }
  }
}

String planMirrorKey(String localKey) => 'plan-cloud-mirror-v1:$localKey';

// Explicit status, never claim confirmation after a failed network request.
String planSyncLabel(PlanSyncOutcome outcome) => switch (outcome) {
  PlanSyncOutcome.localOnly => 'Samo na ovom uređaju',
  PlanSyncOutcome.confirmed => 'Sinkronizirano',
  PlanSyncOutcome.pending => 'Promjene čekaju sinkronizaciju',
  PlanSyncOutcome.conflict => 'Sukob izmjena · ništa nije prepisano',
};
