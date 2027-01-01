import '../workout/workout_session.dart';
import '../sync/workout_wire.dart';
import 'coaching_link.dart';
import 'coaching_subject.dart';

/// The owner's workout is never copied into the writable coaching store.
/// A namespaced view identity prevents collisions with coaching workout IDs;
/// it is not a storage ID and must never be passed to a write adapter.
class SharedPersonalWorkout {
  const SharedPersonalWorkout(this.ownerUid, this.session);
  final String ownerUid;
  final WorkoutSession session;

  WorkoutSession get displaySession => WorkoutSession(
    id: 'personal-share:$ownerUid:${session.id}',
    startedAt: session.startedAt,
    completedAt: session.completedAt,
    exercises: session.exercises,
    notes: session.notes,
  );
}

bool isSharedPersonalView(WorkoutSession session) =>
    session.id.startsWith('personal-share:');

List<WorkoutSession> combineSharedPersonalHistory(
  List<WorkoutSession> own,
  Iterable<SharedPersonalWorkout> shared,
) {
  final results = <String, WorkoutSession>{for (final row in own) row.id: row};
  for (final row in shared) {
    final same = own
        .where((session) => session.id == row.session.id)
        .firstOrNull;
    if (same != null && equivalentWorkouts(same, row.session)) continue;
    final session = row.displaySession;
    results.putIfAbsent(session.id, () => session);
  }
  return results.values.toList()..sort((a, b) {
    final time = b.completedAt!.compareTo(a.completedAt!);
    return time == 0 ? b.id.compareTo(a.id) : time;
  });
}

/// A label is supplied by the recipient, bound to the exact invitation
/// code, and remains private to that account. It is not authorization.
class PersonalShareTarget {
  const PersonalShareTarget(
    this.membership, {
    required this.canCreate,
    this.label,
  });
  final CoachingMembership membership;
  final bool canCreate;
  final String? label;
  String get token => membership.token;
}

abstract interface class PersonalWorkoutShareSource {
  Future<bool> personalSharingEnabled(String uid, void Function() check);
  Future<List<PersonalShareTarget>> personalShareTargets(
    String uid,
    void Function() check,
  );
  Future<void> namePersonalShareTarget(
    CoachingMembership membership,
    String label,
    void Function() check,
  );
  Future<Set<String>> sharedPersonalIds(
    CoachingMembership membership,
    void Function() check,
  );
  Future<void> setPersonalWorkoutShare(
    CoachingMembership membership,
    WorkoutSession workout,
    bool share,
    void Function() check,
  );
  Future<List<SharedPersonalWorkout>> readSharedPersonalWorkouts(
    CoachingSubject subject,
    void Function() check,
  );
}
