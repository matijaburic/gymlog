import '../../core/backend.dart';
import '../workout/workout_session.dart';

typedef RemoteWorkout = ({String id, WorkoutSession? session, bool deleted});
typedef WorkoutPage = ({List<RemoteWorkout> workouts, Object? next});

enum UploadResult {
  confirmed,
  conflict,
  invalidRemote,
  deferredSchema,
  deleted,
}

enum DeletionResult { confirmed, deferred, conflict }

abstract interface class RemoteWorkouts {
  Future<WorkoutPage> page(String uid, Object? cursor, void Function() check);

  Future<DeletionResult> deleteWorkout(
    String uid,
    WorkoutSession session,
    void Function() check,
  );

  Future<UploadResult> upload(
    String uid,
    WorkoutSession session,
    Map<String, Object?> content,
    void Function() check,
  );
}

enum EditResultKind { confirmed, deferred, conflict, deleted }

typedef EditResult = ({EditResultKind kind, WorkoutSession? remote});

/// Separate capability-aware adapter. An older test or backend which does not
/// implement editing can keep durable local intents pending without writes.
abstract interface class RemoteWorkoutEdits {
  Future<EditResult> editWorkout(
    String uid,
    WorkoutSession base,
    WorkoutSession revised, {
    required bool allowCreate,
    required void Function() check,
  });
}

typedef SyncBackend = ({
  String environment,
  String project,
  AccountSource accounts,
  RemoteWorkouts workouts,
});

typedef BackendBootstrap = ({bool configured, SyncBackend? backend});
