@TestOn('browser')
library;

import 'dart:convert';

import 'package:cloud_firestore_web/cloud_firestore_web.dart';
import 'package:firebase_auth_web/firebase_auth_web.dart';
import 'package:firebase_core_web/firebase_core_web.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:gymlog/features/programs/linked_programs.dart';
import 'package:gymlog/features/programs/linked_workouts.dart';
import 'package:gymlog/features/programs/plan_sync.dart';
import 'package:gymlog/features/programs/training_program.dart';
import 'package:gymlog/features/sync/firebase_backend.dart';
import 'package:gymlog/features/sync/sync_backend.dart';
import 'package:gymlog/features/sync/workout_wire.dart';
import 'package:gymlog/features/trainer/coaching_link.dart';
import 'package:gymlog/features/trainer/coaching_subject.dart';
import 'package:gymlog/features/trainer/trainer_roster.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/storage/workout_store_web.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_session.dart';

import 'workout_templates_test.dart' show plan;

const enabled = bool.fromEnvironment('GYMLOG_LINKED_ACCEPTANCE');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'real Chrome/IndexedDB Firebase linked execution from consent through canonical actual and revocation',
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
      final links = account as CoachingLinkSource;
      final plans = account as LinkedProgramSource;
      final cloud = account as PlanCloudSource;
      final writer = account as LinkedWorkoutSource;
      void check() {}
      try {
        await account.signIn('pilot-a@example.test', 'Synthetic-demo-123');
        final trainer = account.currentUid!;
        expect(await account.fetchAdmission(trainer), isTrue);
        await roster.enableTrainer(trainer, check);
        final profile = ClientProfile(
          id: newWorkoutId(),
          name: 'Synthetic execution client',
        );
        expect(await roster.saveClient(trainer, null, profile, check), isTrue);
        final invite = await links.issueInvitation(trainer, profile.id, check);
        final day = ProgramDay(
          id: newWorkoutId(),
          name: 'Synthetic day',
          plan: plan(id: newWorkoutId()),
        );
        final id = newWorkoutId();
        final assignment = AssignedProgram(
          id: newWorkoutId(),
          trainerUid: trainer,
          clientId: profile.id,
          program: TrainingProgram(
            id: newWorkoutId(),
            name: 'Synthetic assignment',
            days: [day],
          ),
          workoutIds: {day.id: id},
        );
        final scope = PlanScope(
          trainer,
          PlanCollection.assignment,
          clientId: profile.id,
        );
        await cloud.writePlan(
          scope,
          expected: null,
          id: assignment.id,
          payload: jsonEncode(assignment.toMap()),
          check: check,
        );
        await plans.publishPlanDays(assignment, check);
        await plans.publishPlanDays(assignment, check);
        await account.signOut();
        await account.signIn('pilot-b@example.test', 'Synthetic-demo-123');
        final client = account.currentUid!;
        expect(client, isNot(trainer));
        final membership = await links.claimInvitation(
          client,
          await links.previewInvitation(client, invite.token, check),
          check,
        );
        await expectLater(
          plans.readLinkedPrograms(client, membership, check),
          throwsA(anything),
        );
        await plans.setLinkedPlanConsent(client, membership, true, check);
        final restored = (await plans.readLinkedPrograms(
          client,
          membership,
          check,
        )).single;
        final target = await writer.prepareLinkedWorkout(
          client,
          membership,
          restored,
          day.id,
          check,
        );
        expect(target.occupied, isFalse);
        final queue = LinkedWorkoutQueue(
          membership,
          createWorkoutStore(
            linkedWorkoutKey('emulator', 'demo-gymlog', membership),
          ),
        );
        var draft = await queue.start(
          restored,
          restored.program.days.single,
          target,
          check,
        );
        expect(
          draft.draft!.session.exercises.every((e) => e.sets.isEmpty),
          isTrue,
        );
        draft = await queue.repository.save(
          draft,
          draft.draft!.withExercises([
            WorkoutExercise(
              exerciseId: 'bench-press',
              exerciseName: 'Bench press',
              sets: [
                const WorkoutSet(
                  id: 'actual-bench',
                  weightKg: 56.5,
                  repetitions: 8.5,
                ),
              ],
            ),
            WorkoutExercise(
              exerciseId: 'air-bike',
              exerciseName: 'Air bike',
              sets: [const WorkoutSet(id: 'actual-bike', durationSeconds: 80)],
            ),
          ]),
        );
        await queue.repository.finish(draft);
        expect((await queue.records())[id]!.state, WorkoutSyncState.pending);
        expect(
          await queue.syncOne(id, restored, writer, check),
          LinkedActualResult.confirmed,
        );
        final actual = (await writer.readLinkedActualHistory(
          client,
          membership,
          check,
        )).single;
        expect(actual.linkedAuthor!.clientUid, client);
        expect(actual.exercises.first.sets.first.repetitions, 8.5);
        expect(actual.exercises.last.sets.first.durationSeconds, 80);
        expect(restored.completedDays([actual]), 1);
        expect(
          await writer.uploadLinkedActual(
            client,
            membership,
            restored,
            actual,
            check,
          ),
          LinkedActualResult.confirmed,
        );
        expect(
          (await backend.workouts.page(client, null, check)).workouts,
          isEmpty,
        );
        expect(
          (await writer.prepareLinkedWorkout(
            client,
            membership,
            restored,
            day.id,
            check,
          )).occupied,
          isTrue,
        );
        await account.signOut();
        await account.signIn('pilot-a@example.test', 'Synthetic-demo-123');
        final coach = await (account as CoachingWorkspaceSource)
            .openCoachingSubject(trainer, profile.id, check);
        final history = (await coach.remote.page(
          trainer,
          null,
          check,
        )).workouts;
        expect(history.single.session!.linkedAuthor!.clientUid, client);
        // Place the v6 result between 50 newer and one older legacy result.
        // The exact +18 linked-history adapter runs next against these same
        // synthetic documents in the same local emulator session.
        final legacy = <WorkoutSession>[];
        for (final minutes in [-1, ...List.generate(50, (i) => i + 1)]) {
          final date = actual.completedAt!.add(Duration(minutes: minutes));
          legacy.add(
            WorkoutSession(
              id: newWorkoutId(),
              startedAt: date.subtract(const Duration(minutes: 1)),
              completedAt: date,
              notes: minutes == -1
                  ? 'Synthetic legacy older'
                  : 'Synthetic legacy newer $minutes',
              exercises: [
                WorkoutExercise(
                  exerciseId: 'bench-press',
                  exerciseName: 'Bench press',
                  sets: [
                    WorkoutSet(
                      id: newWorkoutId(),
                      weightKg: 50,
                      repetitions: 7.5,
                    ),
                  ],
                ),
              ],
            ),
          );
        }
        for (var start = 0; start < legacy.length; start += 8) {
          final outcomes = await Future.wait(
            legacy
                .skip(start)
                .take(8)
                .map(
                  (w) => coach.remote.upload(
                    trainer,
                    w,
                    encodeWorkout(w, trainer),
                    check,
                  ),
                ),
          );
          expect(outcomes.every((r) => r == UploadResult.confirmed), isTrue);
        }
        await account.signOut();
        await account.signIn('pilot-b@example.test', 'Synthetic-demo-123');
        final mixed = await links.sharedHistory(client, membership, check);
        expect(mixed.unreadableRecords, 0);
        expect(mixed.workouts.length, 52);
        expect(
          mixed.workouts.where((w) => w.linkedAuthor != null).single.id,
          id,
        );
        await plans.setLinkedPlanConsent(client, membership, false, check);
        await expectLater(
          writer.uploadLinkedActual(
            client,
            membership,
            restored,
            actual,
            check,
          ),
          throwsA(anything),
        );
        expect((await queue.records())[id]!.state, WorkoutSyncState.confirmed);
      } finally {
        await account.signOut();
      }
    },
    skip: !enabled,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
