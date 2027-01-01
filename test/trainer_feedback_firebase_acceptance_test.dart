@TestOn('browser')
library;

import 'package:cloud_firestore_web/cloud_firestore_web.dart';
import 'package:firebase_auth_web/firebase_auth_web.dart';
import 'package:firebase_core_web/firebase_core_web.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:gymlog/features/sync/firebase_backend.dart';
import 'package:gymlog/features/sync/sync_backend.dart';
import 'package:gymlog/features/sync/workout_wire.dart';
import 'package:gymlog/features/trainer/coaching_link.dart';
import 'package:gymlog/features/trainer/coaching_subject.dart';
import 'package:gymlog/features/trainer/trainer_feedback.dart';
import 'package:gymlog/features/trainer/trainer_roster.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_session.dart';

const enabled = bool.fromEnvironment('GYMLOG_FEEDBACK_ACCEPTANCE');
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'real Chrome Firebase trainer feedback CAS and linked read-only after revocation',
    () async {
      FirebaseCoreWeb.registerWith(webPluginRegistrar);
      FirebaseAuthWeb.registerWith(webPluginRegistrar);
      FirebaseFirestoreWeb.registerWith(webPluginRegistrar);
      final initialized = await bootstrapBackend(
        mode: 'emulator',
        rethrowEmulatorErrors: true,
      );
      final backend = initialized.backend!;
      expect(backend.project, 'demo-gymlog');
      expect(backend.environment, 'emulator');
      final account = backend.accounts;
      final roster = account as TrainerRosterSource;
      final connections = account as CoachingLinkSource;
      final feedback = account as TrainerFeedbackSource;
      void check() {}
      try {
        await account.signIn('pilot-a@example.test', 'Synthetic-demo-123');
        final trainer = account.currentUid!;
        await roster.enableTrainer(trainer, check);
        final profile = ClientProfile(
          id: newWorkoutId(),
          name: 'Synthetic feedback client',
        );
        expect(await roster.saveClient(trainer, null, profile, check), isTrue);
        final coach = await (account as CoachingWorkspaceSource)
            .openCoachingSubject(trainer, profile.id, check);
        final date = DateTime.utc(2027);
        final workout = WorkoutSession(
          id: newWorkoutId(),
          startedAt: date,
          completedAt: date,
          exercises: [
            WorkoutExercise(
              exerciseId: 'custom/čučanj',
              exerciseName: 'Čučanj',
              sets: [
                const WorkoutSet(
                  id: 'synthetic-set',
                  weightKg: 60.5,
                  repetitions: 8.5,
                ),
              ],
            ),
          ],
        );
        expect(
          await coach.remote.upload(
            trainer,
            workout,
            encodeWorkout(workout, trainer),
            check,
          ),
          UploadResult.confirmed,
        );
        // An unregistered client can receive trainer feedback before linking.
        final bundle = await feedback.readTrainerFeedback(
          coach.subject,
          workout.id,
          check,
        );
        expect(bundle!.entries, isEmpty);
        final first = await feedback.saveTrainerFeedback(
          coach.subject,
          workout.id,
          null,
          'Synthetic general',
          expected: null,
          check: check,
        );
        expect(first.revision, 1);
        expect(
          (await feedback.saveTrainerFeedback(
            coach.subject,
            workout.id,
            null,
            'Synthetic general',
            expected: null,
            check: check,
          )).revision,
          1,
        );
        final changed = await feedback.saveTrainerFeedback(
          coach.subject,
          workout.id,
          null,
          'Synthetic updated',
          expected: first,
          check: check,
        );
        expect(changed.revision, 2);
        await expectLater(
          feedback.saveTrainerFeedback(
            coach.subject,
            workout.id,
            null,
            'Stale write',
            expected: first,
            check: check,
          ),
          throwsA(isA<FeedbackConflict>()),
        );
        final exercise = await feedback.saveTrainerFeedback(
          coach.subject,
          workout.id,
          'custom/čučanj',
          'Synthetic exercise',
          expected: null,
          check: check,
        );
        expect(exercise.revision, 1);
        final page = await coach.remote.page(trainer, null, check);
        expect(
          equivalentWorkouts(page.workouts.single.session!, workout),
          isTrue,
        );
        final invite = await connections.issueInvitation(
          trainer,
          profile.id,
          check,
        );
        await account.signOut();
        await account.signIn('pilot-b@example.test', 'Synthetic-demo-123');
        final client = account.currentUid!;
        final member = await connections.claimInvitation(
          client,
          await connections.previewInvitation(client, invite.token, check),
          check,
        );
        final linked = await feedback.readClientFeedback(
          client,
          member,
          workout.id,
          check,
        );
        expect(linked!.entries['workout']!.comment, 'Synthetic updated');
        expect(
          linked.entries[feedbackTargetKey('custom/čučanj')]!.comment,
          'Synthetic exercise',
        );
        expect(equivalentWorkouts(linked.workout, workout), isTrue);
        await expectLater(
          feedback.saveTrainerFeedback(
            coach.subject,
            workout.id,
            null,
            'Client mutation',
            expected: changed,
            check: check,
          ),
          throwsA(anything),
        );
        await connections.revokeCoaching(client, member, check);
        expect(
          (await feedback.readClientFeedback(
            client,
            member,
            workout.id,
            check,
          ))!.entries.length,
          2,
        );
        await account.signOut();
        await account.signIn('pilot-a@example.test', 'Synthetic-demo-123');
        await expectLater(
          feedback.saveTrainerFeedback(
            coach.subject,
            workout.id,
            null,
            'Revoked write',
            expected: changed,
            check: check,
          ),
          throwsA(anything),
        );
        expect(
          (await backend.workouts.page(trainer, null, check)).workouts,
          isEmpty,
        );
      } finally {
        await account.signOut();
      }
    },
    skip: !enabled,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
