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
import 'package:gymlog/features/trainer/personal_workout_sharing.dart';
import 'package:gymlog/features/trainer/trainer_roster.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_session.dart';

const enabled = bool.fromEnvironment('GYMLOG_SHARING_ACCEPTANCE');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'real Chrome: linked trainer sees only opted-in canonical personal workouts',
    () async {
      FirebaseCoreWeb.registerWith(webPluginRegistrar);
      FirebaseAuthWeb.registerWith(webPluginRegistrar);
      FirebaseFirestoreWeb.registerWith(webPluginRegistrar);
      final backend = (await bootstrapBackend(
        mode: 'emulator',
        rethrowEmulatorErrors: true,
      )).backend!;
      expect(backend.project, 'demo-gymlog');
      final account = backend.accounts;
      final roster = account as TrainerRosterSource;
      final connections = account as CoachingLinkSource;
      final sharing = account as PersonalWorkoutShareSource;
      void check() {}
      WorkoutSession workout() => WorkoutSession(
        id: newWorkoutId(),
        startedAt: DateTime.utc(2026, 9, 9),
        completedAt: DateTime.utc(2026, 9, 9),
        exercises: [
          WorkoutExercise(
            exerciseId: 'bench-press',
            exerciseName: 'Bench press',
            sets: [
              const WorkoutSet(
                id: 'synthetic',
                repetitions: 8.5,
                weightKg: 50.5,
              ),
            ],
          ),
        ],
      );
      final historic = workout();
      final private = workout();
      final recent = workout();
      try {
        await account.signIn('pilot-a@example.test', 'Synthetic-demo-123');
        final trainer = account.currentUid!;
        await roster.enableTrainer(trainer, check);
        final profile = ClientProfile(
          id: newWorkoutId(),
          name: 'Synthetic sharing client',
        );
        expect(await roster.saveClient(trainer, null, profile, check), isTrue);
        final subject =
            (await (account as CoachingWorkspaceSource).openCoachingSubject(
              trainer,
              profile.id,
              check,
            )).subject;
        final invite = await connections.issueInvitation(
          trainer,
          profile.id,
          check,
        );
        await account.signOut();
        await account.signIn('pilot-b@example.test', 'Synthetic-demo-123');
        final client = account.currentUid!;
        // A trainer can also be the linked client of another trainer.
        await roster.enableTrainer(client, check);
        for (final session in [historic, private, recent]) {
          expect(
            await backend.workouts.upload(
              client,
              session,
              encodeWorkout(session, client),
              check,
            ),
            UploadResult.confirmed,
          );
        }
        final member = await connections.claimInvitation(
          client,
          await connections.previewInvitation(client, invite.token, check),
          check,
        );
        expect(
          (await sharing.personalShareTargets(client, check)).single.token,
          member.token,
        );
        await sharing.namePersonalShareTarget(
          member,
          'Synthetic trainer name',
          check,
        );
        expect(
          (await sharing.personalShareTargets(client, check)).single.label,
          'Synthetic trainer name',
        );
        expect(await sharing.sharedPersonalIds(member, check), isEmpty);
        for (final session in [historic, historic, recent]) {
          await sharing.setPersonalWorkoutShare(member, session, true, check);
        }
        expect(await sharing.sharedPersonalIds(member, check), {
          historic.id,
          recent.id,
        });
        await account.signOut();
        await account.signIn('pilot-a@example.test', 'Synthetic-demo-123');
        final seen = await sharing.readSharedPersonalWorkouts(subject, check);
        expect(seen.map((row) => row.session.id).toSet(), {
          historic.id,
          recent.id,
        });
        expect(
          seen.every(
            (row) =>
                row.session.exercises.single.sets.single.repetitions == 8.5,
          ),
          isTrue,
        );
        expect(
          (await backend.workouts.page(trainer, null, check)).workouts,
          isEmpty,
        );
        final reopened = await (account as CoachingWorkspaceSource)
            .openCoachingSubject(trainer, profile.id, check);
        final coachingPage = await reopened.remote.page(trainer, null, check);
        expect(coachingPage.workouts, isEmpty);
        await expectLater(
          sharing.setPersonalWorkoutShare(member, private, true, check),
          throwsA(anything),
        );
        await account.signOut();
        await account.signIn('pilot-b@example.test', 'Synthetic-demo-123');
        await sharing.setPersonalWorkoutShare(member, recent, false, check);
        expect(
          (await backend.workouts.page(client, null, check)).workouts,
          hasLength(3),
        );
        await account.signOut();
        await account.signIn('pilot-a@example.test', 'Synthetic-demo-123');
        expect(
          (await sharing.readSharedPersonalWorkouts(
            subject,
            check,
          )).single.session.id,
          historic.id,
        );
        await account.signOut();
        await account.signIn('pilot-b@example.test', 'Synthetic-demo-123');
        await connections.revokeCoaching(client, member, check);
        final revokedTarget = (await sharing.personalShareTargets(
          client,
          check,
        )).single;
        expect(revokedTarget.canCreate, isFalse);
        expect(await sharing.sharedPersonalIds(member, check), {historic.id});
        await sharing.setPersonalWorkoutShare(member, historic, false, check);
        expect(await sharing.sharedPersonalIds(member, check), isEmpty);
        expect(
          (await backend.workouts.page(client, null, check)).workouts,
          hasLength(3),
        );
        await account.signOut();
        await account.signIn('pilot-a@example.test', 'Synthetic-demo-123');
        expect(
          await sharing.readSharedPersonalWorkouts(subject, check),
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
