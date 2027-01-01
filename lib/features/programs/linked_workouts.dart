import 'dart:convert';

import '../../core/backend.dart';
import '../sync/workout_wire.dart';
import '../trainer/coaching_link.dart';
import '../workout/storage/workout_store.dart';
import '../workout/workout_repository.dart';
import '../workout/workout_session.dart';
import 'linked_programs.dart';
import 'training_program.dart';

typedef LinkedDayTarget = ({
  AssignmentDayBinding binding,
  bool occupied,
  WorkoutSession? actual,
});

enum LinkedActualResult { confirmed, conflict }

abstract interface class LinkedWorkoutSource {
  Future<bool> canExecuteLinkedWorkouts(
    String clientUid,
    void Function() check,
  );
  Future<List<WorkoutSession>> readLinkedActualHistory(
    String clientUid,
    CoachingMembership membership,
    void Function() check,
  );
  Future<LinkedDayTarget> prepareLinkedWorkout(
    String clientUid,
    CoachingMembership membership,
    AssignedProgram assignment,
    String dayId,
    void Function() check,
  );
  Future<LinkedActualResult> uploadLinkedActual(
    String clientUid,
    CoachingMembership membership,
    AssignedProgram assignment,
    WorkoutSession session,
    void Function() check,
  );
}

String linkedWorkoutKey(
  String environment,
  String project,
  CoachingMembership member,
) =>
    'linked-actual-v1:${jsonEncode([environment, project, member.clientUid, member.trainerUid, member.clientId, member.token])}';
String linkedWorkspaceIndexKey(
  String environment,
  String project,
  String clientUid,
) => 'linked-workspaces-v1:${jsonEncode([environment, project, clientUid])}';

/// Membership metadata only; no plan or history is copied into the actor's
/// personal store. Register the index before the first local draft so it can
/// be discovered after a restart without relying on a network read.
class LinkedWorkspaceIndex {
  LinkedWorkspaceIndex(this.store, this.clientUid);
  final SyncWorkoutStore store;
  final String clientUid;
  Future<void> remember(CoachingMembership m) async {
    if (m.clientUid != clientUid) throw const SyncCancelledLocal();
    final payload = jsonEncode({
      'inviteId': m.token,
      'clientUid': m.clientUid,
      'trainerUid': m.trainerUid,
      'clientId': m.clientId,
      'linkedAtUs': m.linkedAt.microsecondsSinceEpoch,
    });
    final row = (
      payload: payload,
      state: WorkoutSyncState.local,
      issue: null as String?,
    );
    final previous = (await store.readRecords())[m.token];
    if (previous == row) return;
    if (previous != null ||
        !await store.applyRecords({m.token: (expected: null, next: row)})) {
      throw const StaleWorkout();
    }
  }

  Future<List<CoachingMembership>> read() async {
    final rows = await store.readRecords();
    final result = <CoachingMembership>[];
    for (final entry in rows.entries) {
      final d = jsonDecode(entry.value.payload!) as Map<String, Object?>;
      if (entry.value.state != WorkoutSyncState.local ||
          d.length != 5 ||
          d['inviteId'] != entry.key ||
          d['clientUid'] != clientUid) {
        throw const FormatException('Invalid linked workspace index');
      }
      result.add(
        CoachingMembership(
          token: entry.key,
          clientUid: clientUid,
          trainerUid: d['trainerUid'] as String,
          clientId: d['clientId'] as String,
          linkedAt: DateTime.fromMicrosecondsSinceEpoch(
            d['linkedAtUs'] as int,
            isUtc: true,
          ),
        ),
      );
    }
    return result;
  }
}

class SyncCancelledLocal implements Exception {
  const SyncCancelledLocal();
}

/// Captured actor-specific local store. An upload never rewrites another
/// actor's result or recreates a reserved ID after a conflict.
class LinkedWorkoutQueue {
  LinkedWorkoutQueue(this.member, this.store);
  final CoachingMembership member;
  final SyncWorkoutStore store;
  LocalWorkoutRepository get repository => LocalWorkoutRepository(store: store);

  bool _owns(LinkedWorkoutAuthor? a) =>
      a != null &&
      a.clientUid == member.clientUid &&
      a.trainerUid == member.trainerUid &&
      a.clientId == member.clientId;

  Future<DraftSnapshot> start(
    AssignedProgram assignment,
    ProgramDay day,
    LinkedDayTarget target,
    void Function() check,
  ) async {
    check();
    final b = assignmentDayBinding(assignment, day.id);
    if (target.binding != b ||
        target.occupied ||
        b.trainerUid != member.trainerUid ||
        b.clientId != member.clientId) {
      throw const InvalidWorkout();
    }
    final repo = repository;
    final existing = await repo.loadDraft();
    check();
    if (existing.draft != null) {
      final d = existing.draft!;
      if (!_owns(d.session.linkedAuthor) ||
          d.session.id != b.workoutId ||
          d.session.linkedAuthor!.assignmentId != b.assignmentId ||
          d.session.linkedAuthor!.dayId != b.dayId) {
        throw const StaleWorkout();
      }
      return existing;
    }
    return repo.startLinked(existing, day.plan, b.workoutId, (
      trainerUid: b.trainerUid,
      clientId: b.clientId,
      clientUid: member.clientUid,
      assignmentId: b.assignmentId,
      dayId: b.dayId,
    ));
  }

  Future<DraftSnapshot> resume() async {
    final saved = await repository.loadDraft();
    if (saved.draft != null && !_owns(saved.draft!.session.linkedAuthor)) {
      throw const FormatException('Wrong linked local draft');
    }
    return saved;
  }

  Future<Map<String, StoredWorkout>> records() => store.readRecords();
  Future<void> syncPending(
    LinkedProgramSource plans,
    LinkedWorkoutSource source,
    void Function() check,
  ) async {
    check();
    final pending = (await records()).entries
        .where((e) => e.value.state == WorkoutSyncState.pending)
        .toList();
    check();
    if (pending.isEmpty) return;
    final assignments = await plans.readLinkedPrograms(
      member.clientUid,
      member,
      check,
    );
    check();
    for (final entry in pending) {
      final actual = decodeLocalWorkout(entry.value.payload!);
      final author = actual.linkedAuthor;
      if (!_owns(author)) {
        throw const FormatException('Wrong linked pending author');
      }
      final assignment = assignments
          .where((p) => p.id == author!.assignmentId)
          .firstOrNull;
      if (assignment == null) {
        throw const BackendFailure(BackendFailureKind.access);
      }
      await syncOne(entry.key, assignment, source, check);
    }
  }

  Future<LinkedActualResult> syncOne(
    String workoutId,
    AssignedProgram assignment,
    LinkedWorkoutSource source,
    void Function() check,
  ) async {
    check();
    final old = (await store.readRecords())[workoutId];
    check();
    if (old == null || old.payload == null) throw const StaleWorkout();
    final actual = decodeLocalWorkout(old.payload!);
    final a = actual.linkedAuthor;
    if (!_owns(a) ||
        actual.id != workoutId ||
        a!.assignmentId != assignment.id ||
        assignment.workoutIds[a.dayId] != workoutId) {
      throw const FormatException('Wrong pending linked workout');
    }
    if (old.state == WorkoutSyncState.confirmed) {
      return LinkedActualResult.confirmed;
    }
    if (old.state == WorkoutSyncState.conflict) {
      return LinkedActualResult.conflict;
    }
    if (old.state != WorkoutSyncState.pending) throw const StaleWorkout();
    encodeLinkedWorkout(actual);
    final result = await source.uploadLinkedActual(
      member.clientUid,
      member,
      assignment,
      actual,
      check,
    );
    check();
    final next = (
      payload: old.payload,
      state: result == LinkedActualResult.confirmed
          ? WorkoutSyncState.confirmed
          : WorkoutSyncState.conflict,
      issue: result == LinkedActualResult.confirmed ? null : 'linked-conflict',
    );
    if (!await store.applyRecords({workoutId: (expected: old, next: next)})) {
      final current = (await store.readRecords())[workoutId];
      if (current != next) throw const StaleWorkout();
    }
    check();
    return result;
  }
}
