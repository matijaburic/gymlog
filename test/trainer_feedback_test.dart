import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/core/backend.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/trainer/coaching_link.dart';
import 'package:gymlog/features/trainer/coaching_subject.dart';
import 'package:gymlog/features/trainer/trainer_feedback.dart';
import 'package:gymlog/features/trainer/trainer_feedback_dialog.dart';
import 'package:gymlog/features/workout/workout_session.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_workout_store.dart';
import 'widget_test.dart' show input, tapVisible;
import 'workout_sync_test.dart' show FakeAccounts, FakeRemote;

final subject = CoachingSubject(
  trainerUid: 'A',
  clientId: 'b' * 32,
  name: 'Synthetic',
);
final workout = WorkoutSession(
  id: 'a' * 32,
  startedAt: DateTime.utc(2027),
  completedAt: DateTime.utc(2027),
  exercises: [
    WorkoutExercise(
      exerciseId: 'custom/čučanj',
      exerciseName: 'Čučanj',
      sets: [const WorkoutSet(id: 'set', repetitions: 8.5)],
    ),
  ],
);

class _Account extends AccountController {
  _Account(this.initial);
  final WorkoutAccess initial;
  @override
  AccountView build() => AccountView(AccountStatus.authorized, access: initial);
  void change(
    WorkoutAccess? access, {
    AccountStatus status = AccountStatus.authorized,
  }) {
    state = AccountView(status, access: access);
  }
}

class _Feedback extends FakeAccounts implements TrainerFeedbackSource {
  final records = <String, TrainerFeedback>{};
  bool fail = false, denied = false;
  int attempts = 0;
  int saves = 0;
  TrainerFeedback record(String? target, String comment, int revision) =>
      TrainerFeedback(
        trainerUid: 'A',
        clientId: subject.clientId,
        workoutId: workout.id,
        exerciseId: target,
        comment: comment,
        revision: revision,
        createdAt: DateTime.utc(2027),
        updatedAt: DateTime.utc(2027),
      );
  @override
  Future<FeedbackBundle?> readTrainerFeedback(
    CoachingSubject subject,
    String id,
    void Function() check,
  ) async {
    check();
    expect(subject.clientId, 'b' * 32);
    expect(id, workout.id);
    if (denied) throw const BackendFailure(BackendFailureKind.access);
    return FeedbackBundle(workout, records.values);
  }

  @override
  Future<FeedbackBundle?> readClientFeedback(
    String uid,
    CoachingMembership membership,
    String id,
    void Function() check,
  ) async {
    check();
    expect(uid, 'B');
    expect(membership.clientUid, 'B');
    return FeedbackBundle(workout, records.values);
  }

  @override
  Future<TrainerFeedback> saveTrainerFeedback(
    CoachingSubject subject,
    String id,
    String? exerciseId,
    String comment, {
    required TrainerFeedback? expected,
    required void Function() check,
  }) async {
    check();
    attempts++;
    if (denied) throw const BackendFailure(BackendFailureKind.access);
    if (fail) throw const BackendFailure(BackendFailureKind.network);
    final key = feedbackTargetKey(exerciseId), old = records[key];
    if (expected?.revision != old?.revision) throw const FeedbackConflict();
    saves++;
    return records[key] = record(exerciseId, comment, (old?.revision ?? 0) + 1);
  }
}

Future<_Account> _open(
  WidgetTester tester,
  _Feedback source,
  WorkoutAccess access, {
  CoachingMembership? membership,
}) async {
  final controller = _Account(access);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        accountProvider.overrideWith(() => controller),
        workoutAccessProvider.overrideWith(
          (ref) => ref.watch(accountProvider).access,
        ),
        backendBootstrapProvider.overrideWithValue((
          configured: true,
          backend: (
            environment: 'demo',
            project: 'demo',
            accounts: source,
            workouts: FakeRemote(),
          ),
        )),
      ],
      child: MaterialApp(
        home: TrainerFeedbackDialog(
          access: access,
          workoutId: workout.id,
          membership: membership,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

void main() {
  test(
    'feedback keys are deterministic and Unicode/slashes are safely encoded',
    () {
      expect(feedbackTargetKey(null), 'workout');
      expect(feedbackTargetKey('custom/čučanj'), isNot(contains('/')));
      expect(
        feedbackTargetKey('custom/čučanj'),
        isNot(feedbackTargetKey('custom/čučanj2')),
      );
      expect(validFeedbackComment('ž' * 2000), isTrue);
      expect(validFeedbackComment('ž' * 2001), isFalse);
    },
  );
  testWidgets(
    'trainer saves general and exercise feedback, keeps failed draft, detects stale revision and hides on switch',
    (tester) async {
      final source = _Feedback()..uid = 'A';
      final access = WorkoutAccess(
        MemoryWorkoutStore(),
        uid: 'A',
        coaching: subject,
      );
      final account = await _open(tester, source, access);
      await tester.enterText(input('Komentar'), 'Odlično odrađeno');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Spremi komentar'));
      expect(source.records['workout']!.comment, 'Odlično odrađeno');
      await tapVisible(tester, find.byType(DropdownButton<String>));
      await tapVisible(tester, find.text('Čučanj').last);
      await tester.enterText(input('Komentar'), 'Smanji opterećenje');
      await tester.pumpAndSettle();
      source.fail = true;
      await tapVisible(tester, find.text('Spremi komentar'));
      expect(
        tester.widget<TextField>(input('Komentar')).controller!.text,
        'Smanji opterećenje',
      );
      expect(source.records.length, 1);
      source.fail = false;
      source.records[feedbackTargetKey('custom/čučanj')] = source.record(
        'custom/čučanj',
        'Drugi uređaj',
        1,
      );
      await tapVisible(tester, find.text('Spremi komentar'));
      expect(
        find.textContaining('promijenjen je na drugom uređaju'),
        findsOneWidget,
      );
      expect(
        source.records[feedbackTargetKey('custom/čučanj')]!.comment,
        'Drugi uređaj',
      );
      await tapVisible(tester, find.text('Osvježi komentare'));
      expect(
        find.textContaining('Trenutno spremljeno: Drugi uređaj'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(input('Komentar')).controller!.text,
        'Smanji opterećenje',
      );
      await tapVisible(tester, find.text('Spremi komentar'));
      expect(source.records[feedbackTargetKey('custom/čučanj')]!.revision, 2);
      expect(
        source.records[feedbackTargetKey('custom/čučanj')]!.comment,
        'Smanji opterećenje',
      );
      account.change(WorkoutAccess(MemoryWorkoutStore(), uid: 'B'));
      await tester.pumpAndSettle();
      expect(find.text('Smanji opterećenje'), findsNothing);
      expect(input('Komentar'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'trainer access denial hides prior server content and requires fresh authorization before save',
    (tester) async {
      final source = _Feedback()..uid = 'A';
      source.records['workout'] = source.record(null, 'Old server comment', 1);
      source.records[feedbackTargetKey('custom/čučanj')] = source.record(
        'custom/čučanj',
        'Private exercise comment',
        1,
      );
      final access = WorkoutAccess(
        MemoryWorkoutStore(),
        uid: 'A',
        coaching: subject,
      );
      await _open(tester, source, access);
      expect(find.text('Private exercise comment'), findsOneWidget);
      await tester.enterText(input('Komentar'), 'My unsaved draft');
      await tester.pumpAndSettle();
      source.denied = true;
      await tapVisible(tester, find.text('Spremi komentar'));
      expect(source.attempts, 1);
      expect(find.text('Old server comment'), findsNothing);
      expect(find.text('Private exercise comment'), findsNothing);
      expect(input('Komentar'), findsNothing);
      expect(find.text('Spremi komentar'), findsNothing);
      await tapVisible(tester, find.text('Osvježi komentare'));
      expect(input('Komentar'), findsNothing);
      expect(source.attempts, 1);
      source.denied = false;
      await tapVisible(tester, find.text('Osvježi komentare'));
      expect(
        tester.widget<TextField>(input('Komentar')).controller!.text,
        'My unsaved draft',
      );
      await tapVisible(tester, find.text('Spremi komentar'));
      expect(source.saves, 1);
      expect(source.records['workout']!.comment, 'My unsaved draft');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'linked client reads intended comments without write controls; offline hides foreign data',
    (tester) async {
      final source = _Feedback()..uid = 'B';
      source.records['workout'] = source.record(
        null,
        'Synthetic general comment',
        1,
      );
      source.records[feedbackTargetKey('custom/čučanj')] = source.record(
        'custom/čučanj',
        'Synthetic exercise comment',
        1,
      );
      final access = WorkoutAccess(MemoryWorkoutStore(), uid: 'B');
      final member = CoachingMembership(
        token: 'c' * 32,
        clientUid: 'B',
        trainerUid: 'A',
        clientId: subject.clientId,
        linkedAt: DateTime.utc(2027),
      );
      final account = await _open(tester, source, access, membership: member);
      expect(find.text('Synthetic general comment'), findsOneWidget);
      expect(find.text('Synthetic exercise comment'), findsOneWidget);
      expect(input('Komentar'), findsNothing);
      expect(find.text('Spremi komentar'), findsNothing);
      account.change(access, status: AccountStatus.offline);
      await tester.pumpAndSettle();
      expect(find.text('Synthetic general comment'), findsNothing);
      expect(find.text('Synthetic exercise comment'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
