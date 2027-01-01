import 'dart:convert';

import '../workout/workout_session.dart';
import 'coaching_link.dart';
import 'coaching_subject.dart';

const feedbackMaxLength = 2000;
final _feedbackSessionId = RegExp(r'^[0-9a-f]{32}$');

String feedbackTargetKey(String? exerciseId) {
  if (exerciseId == null) return 'workout';
  if (exerciseId.isEmpty || utf8.encode(exerciseId).length > 768) {
    throw const FormatException('Invalid feedback exercise');
  }
  return 'e-${base64Url.encode(utf8.encode(exerciseId)).replaceAll('=', '')}';
}

bool validFeedbackComment(String comment) =>
    comment.runes.length <= feedbackMaxLength &&
    utf8.encode(comment).length <= 6000 &&
    (comment.isEmpty || comment.trim().isNotEmpty);

class TrainerFeedback {
  TrainerFeedback({
    required this.trainerUid,
    required this.clientId,
    required this.workoutId,
    required this.exerciseId,
    required this.comment,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
  }) {
    if (trainerUid.isEmpty ||
        !_feedbackSessionId.hasMatch(clientId) ||
        !_feedbackSessionId.hasMatch(workoutId) ||
        !validFeedbackComment(comment) ||
        revision < 1 ||
        revision > maxExactRepetitions ||
        updatedAt.isBefore(createdAt)) {
      throw const FormatException('Invalid trainer feedback');
    }
    feedbackTargetKey(exerciseId);
  }
  final String trainerUid, clientId, workoutId, comment;
  final String? exerciseId;
  final int revision;
  final DateTime createdAt, updatedAt;
  String get key => feedbackTargetKey(exerciseId);

  bool sameRevision(TrainerFeedback other) =>
      trainerUid == other.trainerUid &&
      clientId == other.clientId &&
      workoutId == other.workoutId &&
      exerciseId == other.exerciseId &&
      revision == other.revision &&
      comment == other.comment &&
      createdAt == other.createdAt;

  Map<String, Object?> get content => {
    'schemaVersion': 1,
    'trainerUid': trainerUid,
    'clientId': clientId,
    'workoutId': workoutId,
    'exerciseId': exerciseId,
    'comment': comment,
    'revision': revision,
  };
}

class FeedbackBundle {
  FeedbackBundle(this.workout, Iterable<TrainerFeedback> entries)
    : entries = Map.unmodifiable({for (final item in entries) item.key: item});
  final WorkoutSession workout;
  final Map<String, TrainerFeedback> entries;
}

class FeedbackConflict implements Exception {
  const FeedbackConflict();
}

abstract interface class TrainerFeedbackSource {
  /// Null means the explicit feedback capability is disabled, not an empty
  /// history. All foreign records are freshly authorized server reads.
  Future<FeedbackBundle?> readTrainerFeedback(
    CoachingSubject subject,
    String workoutId,
    void Function() check,
  );
  Future<FeedbackBundle?> readClientFeedback(
    String clientUid,
    CoachingMembership membership,
    String workoutId,
    void Function() check,
  );
  Future<TrainerFeedback> saveTrainerFeedback(
    CoachingSubject subject,
    String workoutId,
    String? exerciseId,
    String comment, {
    required TrainerFeedback? expected,
    required void Function() check,
  });
}
