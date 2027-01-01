import '../trainer/coaching_link.dart';
import 'training_program.dart';

final _recordId = RegExp(r'^[0-9a-f]{32}$');

typedef LinkedPlanAccess = ({bool available, bool consented, bool revoked});

/// The exact reciprocal typed binding authorized by the server, not a value
/// supplied by an editor or asserted in the opaque assignment JSON.
typedef AssignmentDayBinding = ({
  String trainerUid,
  String clientId,
  String assignmentId,
  String dayId,
  String workoutId,
});

AssignmentDayBinding assignmentDayBinding(
  AssignedProgram assignment,
  String dayId,
) {
  final workoutId = assignment.workoutIds[dayId];
  if (assignment.trainerUid.isEmpty ||
      !_recordId.hasMatch(assignment.clientId) ||
      !_recordId.hasMatch(assignment.id) ||
      !_recordId.hasMatch(dayId) ||
      !_recordId.hasMatch(workoutId ?? '') ||
      !assignment.program.days.any((day) => day.id == dayId)) {
    throw const FormatException('Unusable assignment day identity');
  }
  return (
    trainerUid: assignment.trainerUid,
    clientId: assignment.clientId,
    assignmentId: assignment.id,
    dayId: dayId,
    workoutId: workoutId!,
  );
}

/// No arbitrary subject selection or raw database mutation is exposed.
/// Client plan access is explicitly server-only. Actual execution is a
/// separate adapter/approval boundary and is not authorized by this source.
abstract interface class LinkedProgramSource {
  Future<bool> canPublishPlanDays(String trainerUid, void Function() check);
  Future<void> publishPlanDays(
    AssignedProgram assignment,
    void Function() check,
  );
  Future<LinkedPlanAccess> linkedPlanAccess(
    String clientUid,
    CoachingMembership membership,
    void Function() check,
  );
  Future<void> setLinkedPlanConsent(
    String clientUid,
    CoachingMembership membership,
    bool enabled,
    void Function() check,
  );
  Future<List<AssignedProgram>> readLinkedPrograms(
    String clientUid,
    CoachingMembership membership,
    void Function() check,
  );
  Future<AssignmentDayBinding> verifyLinkedDay(
    String clientUid,
    CoachingMembership membership,
    AssignedProgram assignment,
    String dayId,
    void Function() check,
  );
}
