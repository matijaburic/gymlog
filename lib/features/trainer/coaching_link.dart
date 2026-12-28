import '../health/health_record.dart';
import '../workout/workout_session.dart';

enum CoachingLinkStatus { unlinked, linked, revoked }

final coachingTokenPattern = RegExp(r'^[0-9a-f]{32}$');

class CoachingInvitation {
  CoachingInvitation({
    required this.token,
    required this.trainerUid,
    required this.clientId,
    required this.expiresAt,
  }) {
    if (!coachingTokenPattern.hasMatch(token) ||
        !coachingTokenPattern.hasMatch(clientId) ||
        trainerUid.isEmpty) {
      throw const FormatException('Invalid invitation');
    }
  }

  final String token;
  final String trainerUid;
  final String clientId;
  final DateTime expiresAt;
}

class CoachingMembership {
  CoachingMembership({
    required this.token,
    required this.clientUid,
    required this.trainerUid,
    required this.clientId,
    required this.linkedAt,
  }) {
    if (!coachingTokenPattern.hasMatch(token) ||
        !coachingTokenPattern.hasMatch(clientId) ||
        trainerUid.isEmpty ||
        clientUid.isEmpty ||
        trainerUid == clientUid) {
      throw const FormatException('Invalid membership');
    }
  }

  final String token;
  final String clientUid;
  final String trainerUid;
  final String clientId;
  final DateTime linkedAt;
}

typedef SharedCoachingHistory = ({
  CoachingMembership membership,
  bool revoked,
  List<WorkoutSession> workouts,
  List<HealthRecord> measurements,
  bool healthAvailable,
  int unreadableRecords,
});

/// Explicitly separate read-only linked-client history from personal stores,
/// trainer-scoped writable adapters, and offline synchronization queues.
abstract interface class CoachingLinkSource {
  Future<bool> linkCapability(String uid, void Function() check);
  Future<CoachingLinkStatus> trainerLinkStatus(
    String trainerUid,
    String clientId,
    void Function() check,
  );
  Future<CoachingInvitation> issueInvitation(
    String trainerUid,
    String clientId,
    void Function() check,
  );
  Future<void> cancelInvitation(
    String trainerUid,
    String token,
    void Function() check,
  );
  Future<CoachingInvitation> previewInvitation(
    String clientUid,
    String token,
    void Function() check,
  );
  Future<CoachingMembership> claimInvitation(
    String clientUid,
    CoachingInvitation invitation,
    void Function() check,
  );
  Future<List<CoachingMembership>> memberships(
    String uid,
    void Function() check,
  );
  Future<SharedCoachingHistory> sharedHistory(
    String uid,
    CoachingMembership membership,
    void Function() check,
  );
  Future<void> revokeCoaching(
    String uid,
    CoachingMembership membership,
    void Function() check,
  );
}
