import 'dart:convert';

import '../sync/workout_wire.dart';
import 'workout_session.dart';

/// One atomic row contains the exact pre-edit bytes and the proposed version.
/// A conflict retains the proposal and any valid remote counterpart, without
/// allowing this intent to retry or masquerade as an ordinary upload.
class WorkoutEditIntent {
  const WorkoutEditIntent({
    required this.basePayload,
    required this.nextPayload,
    required this.allowCreate,
    this.conflicted = false,
    this.remotePayload,
  });

  final String basePayload;
  final String nextPayload;
  final bool allowCreate;
  final bool conflicted;
  final String? remotePayload;

  String encode() => jsonEncode({
    'editIntent': 1,
    'base': basePayload,
    'next': nextPayload,
    'allowCreate': allowCreate,
    'conflicted': conflicted,
    'remote': remotePayload,
  });

  static WorkoutEditIntent decode(Map<String, Object?> data) {
    const keys = {
      'editIntent',
      'base',
      'next',
      'allowCreate',
      'conflicted',
      'remote',
    };
    if (data.length != keys.length ||
        !keys.every(data.containsKey) ||
        data['editIntent'] != 1 ||
        data['editIntent'] is! int ||
        data['base'] is! String ||
        data['next'] is! String ||
        data['allowCreate'] is! bool ||
        data['conflicted'] is! bool ||
        (data['remote'] != null && data['remote'] is! String) ||
        (data['conflicted'] == false && data['remote'] != null)) {
      throw const FormatException('Invalid completed workout edit intent');
    }
    return WorkoutEditIntent(
      basePayload: data['base'] as String,
      nextPayload: data['next'] as String,
      allowCreate: data['allowCreate'] as bool,
      conflicted: data['conflicted'] as bool,
      remotePayload: data['remote'] as String?,
    );
  }

  ({WorkoutSession base, WorkoutSession next}) validate(String uid, String id) {
    if (conflicted) throw const FormatException('Terminal edit conflict');
    final base = decodeDeletionIntent(basePayload, uid: uid, id: id);
    final next = decodeDeletionIntent(nextPayload, uid: uid, id: id);
    if (!equivalentWorkouts(revisedWorkout(base, next), next) ||
        (allowCreate && base.editRevision != 0)) {
      throw const FormatException('Invalid completed edit revision');
    }
    // Validate the actual proposed cloud wire before using the adapter.
    encodeWorkout(next, uid);
    return (base: base, next: next);
  }

  WorkoutEditIntent asConflict(WorkoutSession? remote) => WorkoutEditIntent(
    basePayload: basePayload,
    nextPayload: nextPayload,
    allowCreate: allowCreate,
    conflicted: true,
    remotePayload: remote == null ? null : jsonEncode(remote.toMap()),
  );

  /// While pending, show the locally committed edit; a terminal conflict
  /// displays the authoritative counterpart (or the retained prior version).
  String get visiblePayload =>
      conflicted ? remotePayload ?? basePayload : nextPayload;
}
