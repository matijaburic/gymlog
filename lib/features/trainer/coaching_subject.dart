import 'dart:convert';

import '../sync/sync_backend.dart';
import 'trainer_roster.dart';

/// The stable coaching subject is a trainer UID plus the roster's random ID.
/// Neither a client email nor an invented Auth UID is used for storage.
class CoachingSubject {
  CoachingSubject({
    required this.trainerUid,
    required this.clientId,
    required this.name,
  }) {
    if (trainerUid.isEmpty ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(clientId) ||
        !ClientProfile.validText(name, 120)) {
      throw const FormatException('Invalid coaching subject');
    }
  }

  final String trainerUid;
  final String clientId;
  final String name;

  String scopeKey(String environment, String project) =>
      storageKey(environment, project, trainerUid, clientId);

  static String storageKey(
    String environment,
    String project,
    String trainerUid,
    String clientId,
  ) => jsonEncode([environment, project, trainerUid, 'coaching-v1', clientId]);
}

/// A verified subject and its already bound remote adapter are created
/// together after a live, owner-scoped authorization check.
typedef OpenCoachingSubject = ({
  CoachingSubject subject,
  RemoteWorkouts remote,
});

abstract interface class CoachingWorkspaceSource {
  Future<OpenCoachingSubject> openCoachingSubject(
    String trainerUid,
    String clientId,
    void Function() check,
  );
}
