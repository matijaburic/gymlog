import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:gymlog/core/backend.dart';
import 'package:gymlog/features/health/health_record.dart';
import 'package:gymlog/features/profile/registration_role.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/trainer/coaching_link.dart';
import 'package:gymlog/features/programs/linked_programs.dart';
import 'package:gymlog/features/programs/training_program.dart';
import 'package:gymlog/features/trainer/coaching_link_panel.dart';
import 'package:gymlog/features/trainer/trainer_roster.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_controller.dart';
import 'package:gymlog/features/workout/workout_session.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_registration_role_store.dart';
import 'support/memory_workout_store.dart';
import 'widget_test.dart' show input, tapVisible;
import 'workout_sync_test.dart' show FakeAccounts, FakeRemote;
import 'workout_templates_test.dart' show plan;

final _profile = ClientProfile(
  id: 'ab' * 16,
  name: 'Synthetic coaching client',
  contact: 'PRIVATE CONTACT',
  notes: 'PRIVATE NOTE',
);
final _token = 'cd' * 16;

void main() {
  test(
    'typed assignment binding preserves exact IDs and rejects unknown days',
    () {
      final assignment = _syntheticAssignment();
      final binding = assignmentDayBinding(assignment, 'd' * 32);
      expect(binding.workoutId, 'e' * 32);
      expect(binding.assignmentId, assignment.id);
      expect(
        () => assignmentDayBinding(assignment, 'f' * 32),
        throwsFormatException,
      );
      final legacy = AssignedProgram(
        id: assignment.id,
        trainerUid: 'A',
        clientId: assignment.clientId,
        program: TrainingProgram(
          id: 'f' * 32,
          name: 'Legacy',
          days: [ProgramDay(id: 'legacy', name: 'Day', plan: plan())],
        ),
        workoutIds: {'legacy': 'e' * 32},
      );
      expect(
        () => assignmentDayBinding(legacy, 'legacy'),
        throwsFormatException,
      );
      expect(legacy.workoutIds['legacy'], 'e' * 32);
    },
  );

  testWidgets(
    'linked plan consent is explicit, revoke hides plans, account switch hides private UI',
    (tester) async {
      final auth = _LinkAccounts()..executionAvailable = true;
      addTearDown(auth.identities.close);
      auth.members.add(
        CoachingMembership(
          token: _token,
          clientUid: 'B',
          trainerUid: 'A',
          clientId: _profile.id,
          linkedAt: DateTime.utc(2026),
        ),
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final stores = <String, MemoryWorkoutStore>{};
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationRoleStoreProvider.overrideWithValue(
              MemoryRegistrationRoleStore(),
            ),
            backendBootstrapProvider.overrideWithValue((
              configured: true,
              backend: (
                environment: 'emulator',
                project: 'demo-gymlog',
                accounts: auth,
                workouts: FakeRemote(),
              ),
            )),
            scopedStoreFactoryProvider.overrideWithValue(
              (key) => stores.putIfAbsent(key, MemoryWorkoutStore.new),
            ),
            workoutRepositoryProvider.overrideWithValue(
              LocalWorkoutRepository(store: MemoryWorkoutStore()),
            ),
          ],
          child: const GymLog(),
        ),
      );
      auth.emit('B');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Profil'));
      await tapVisible(tester, find.text('Treninzi s trenerom'));
      await tapVisible(tester, find.text('Dodijeljeni programi'));
      expect(find.text('Synthetic assigned plan'), findsNothing);
      await tapVisible(tester, find.text('Dopusti samostalno treniranje'));
      expect(auth.executionConsent, isFalse);
      await tapVisible(tester, find.text('Dopusti'));
      expect(auth.executionConsent, isTrue);
      expect(find.text('Synthetic assigned plan'), findsOneWidget);
      auth.failPlanRead = true;
      await tapVisible(tester, find.text('Osvježi programe'));
      expect(find.text('Synthetic assigned plan'), findsNothing);
      expect(find.text('Nema dodijeljenih programa.'), findsNothing);
      await tapVisible(
        tester,
        find.text('Opozovi dopuštenje za samostalno treniranje'),
      );
      expect(auth.executionConsent, isFalse);
      expect(find.text('Synthetic assigned plan'), findsNothing);
      auth.failPlanRead = false;
      await tapVisible(tester, find.text('Dopusti samostalno treniranje'));
      await tapVisible(tester, find.text('Dopusti'));
      expect(find.text('Synthetic assigned plan'), findsOneWidget);
      auth.emit('C');
      await tester.pumpAndSettle();
      expect(find.text('Synthetic assigned plan'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Trainer invitation, explicit client consent, read-only shared history and revocation without personal import',
    (tester) async {
      final auth = _LinkAccounts();
      addTearDown(auth.identities.close);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final stores = <String, MemoryWorkoutStore>{};
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationRoleStoreProvider.overrideWithValue(
              MemoryRegistrationRoleStore(),
            ),
            backendBootstrapProvider.overrideWithValue((
              configured: true,
              backend: (
                environment: 'emulator',
                project: 'demo-gymlog',
                accounts: auth,
                workouts: FakeRemote(),
              ),
            )),
            scopedStoreFactoryProvider.overrideWithValue(
              (key) => stores.putIfAbsent(key, MemoryWorkoutStore.new),
            ),
            workoutRepositoryProvider.overrideWithValue(
              LocalWorkoutRepository(store: MemoryWorkoutStore()),
            ),
          ],
          child: const GymLog(),
        ),
      );
      auth.emit('A');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Profil'));
      await tapVisible(tester, find.text('Klijenti'));
      await tapVisible(tester, find.text('Pozovi klijenta da poveže račun'));
      expect(auth.issued, 1);
      expect(
        find.byKey(const ValueKey('coaching-invite-token')),
        findsOneWidget,
      );
      expect(auth.members, isEmpty);
      auth.emit('B');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('coaching-invite-token')), findsNothing);
      expect(find.text(_profile.name), findsNothing);
      await tapVisible(tester, find.text('Treninzi s trenerom'));
      await tester.enterText(input('Kod pozivnice'), _token);
      await tapVisible(tester, find.text('Provjeri pozivnicu'));
      expect(auth.members, isEmpty);
      expect(find.text('Potvrdi povezivanje'), findsOneWidget);
      await tapVisible(tester, find.text('Potvrdi povezivanje'));
      expect(auth.members.single.clientUid, 'B');
      expect(auth.members.single.clientId, _profile.id);
      auth.emit('A');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Klijenti'));
      await tapVisible(tester, find.text('Provjeri povezivanje računa'));
      expect(find.text('Račun klijenta je povezan.'), findsOneWidget);
      auth.emit('B');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Treninzi s trenerom'));
      await tapVisible(tester, find.byKey(ValueKey(_token)));
      expect(find.text('Povezani klijentski treninzi'), findsOneWidget);
      expect(find.text('PRIVATE CONTACT'), findsNothing);
      expect(find.text('PRIVATE NOTE'), findsNothing);
      final shared = auth.sharedWorkout;
      await tapVisible(
        tester,
        find.text(
          MaterialLocalizations.of(
            tester.element(find.byType(CoachingLinkPanel)),
          ).formatFullDate(shared.completedAt!.toLocal()),
        ),
      );
      expect(find.text('Synthetic shared Bench press'), findsOneWidget);
      expect(find.text('Izbriši trening'), findsNothing);
      expect(find.text('Uredi trening'), findsNothing);
      await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Napredak'));
      await tapVisible(tester, find.byType(DropdownButton<String>));
      await tapVisible(tester, find.text('Synthetic shared Bench press').last);
      expect(find.text('Ukupno ponavljanja'), findsWidgets);
      await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Mjerenja'));
      expect(find.textContaining('Tjelesna težina'), findsWidgets);
      await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Testovi'));
      expect(find.textContaining('KF1'), findsWidgets);
      auth.failHistory = true;
      await tapVisible(tester, find.text('Osvježi povijest'));
      expect(find.text('Povezani klijentski treninzi'), findsNothing);
      expect(
        find.textContaining('Nema potvrde s poslužitelja'),
        findsOneWidget,
      );
      // History remains unavailable; revocation must still be independently
      // reachable through the exact membership and confirmed without refresh.
      await tapVisible(tester, find.text('Opozovi pristup trenera'));
      expect(auth.revoked, isFalse);
      await tapVisible(tester, find.text('Potvrdi opoziv'));
      expect(auth.revoked, isTrue);
      expect(find.text('Pristup trenera je opozvan'), findsOneWidget);
      expect(
        find.text(
          'Pristup trenera je opozvan. Spremljeni treninzi ostaju ti dostupni.',
        ),
        findsOneWidget,
      );
      expect(auth.failHistory, isTrue);
      auth.failHistory = false;
      await tapVisible(tester, find.byKey(ValueKey(_token)));
      expect(find.text('Spremljena povijest nakon opoziva'), findsOneWidget);
      final personal =
          stores[accountStorageKey('emulator', 'demo-gymlog', 'B')]!;
      expect(await personal.readRecords(), isEmpty);
      await tapVisible(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Povijest'),
        ),
      );
      expect(find.text('Synthetic shared Bench press'), findsNothing);
      await tapVisible(tester, find.text('Profil'));
      await tapVisible(tester, find.text('Treninzi s trenerom'));
      auth.holdHistory = Completer<void>();
      await tester.ensureVisible(find.byKey(ValueKey(_token)));
      await tester.tap(find.byKey(ValueKey(_token)));
      await tester.pump();
      auth.emit('C');
      await tester.pumpAndSettle();
      auth.holdHistory!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Pristup trenera je opozvan'), findsNothing);
      expect(find.text('Synthetic shared Bench press'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

AssignedProgram _syntheticAssignment() => AssignedProgram(
  id: 'a' * 32,
  trainerUid: 'A',
  clientId: _profile.id,
  program: TrainingProgram(
    id: 'b' * 32,
    name: 'Synthetic assigned plan',
    days: [
      ProgramDay(
        id: 'd' * 32,
        name: 'Day 1',
        plan: plan(id: 'c' * 32),
      ),
    ],
  ),
  workoutIds: {'d' * 32: 'e' * 32},
);

class _LinkAccounts extends FakeAccounts
    implements CoachingLinkSource, TrainerRosterSource, LinkedProgramSource {
  bool executionAvailable = false;
  bool executionConsent = false;
  bool failPlanRead = false;
  void _executionCheck(
    String actor,
    CoachingMembership membership,
    void Function() check,
  ) {
    check();
    if (uid != actor ||
        actor != membership.clientUid ||
        !members.any(
          (m) => m.token == membership.token && m.clientUid == actor,
        )) {
      throw const BackendFailure(BackendFailureKind.access);
    }
  }

  @override
  Future<bool> canPublishPlanDays(
    String trainerUid,
    void Function() check,
  ) async {
    check();
    return false;
  }

  @override
  Future<void> publishPlanDays(
    AssignedProgram assignment,
    void Function() check,
  ) async {
    throw const BackendFailure(BackendFailureKind.access);
  }

  @override
  Future<LinkedPlanAccess> linkedPlanAccess(
    String clientUid,
    CoachingMembership membership,
    void Function() check,
  ) async {
    _executionCheck(clientUid, membership, check);
    return (
      available: executionAvailable && !revoked,
      consented: executionConsent,
      revoked: revoked,
    );
  }

  @override
  Future<void> setLinkedPlanConsent(
    String clientUid,
    CoachingMembership membership,
    bool enabled,
    void Function() check,
  ) async {
    _executionCheck(clientUid, membership, check);
    if (enabled && (!executionAvailable || revoked)) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    executionConsent = enabled;
  }

  @override
  Future<List<AssignedProgram>> readLinkedPrograms(
    String clientUid,
    CoachingMembership membership,
    void Function() check,
  ) async {
    final access = await linkedPlanAccess(clientUid, membership, check);
    if (!access.available || !access.consented || failPlanRead) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    return [_syntheticAssignment()];
  }

  @override
  Future<AssignmentDayBinding> verifyLinkedDay(
    String clientUid,
    CoachingMembership membership,
    AssignedProgram assignment,
    String dayId,
    void Function() check,
  ) async {
    await readLinkedPrograms(clientUid, membership, check);
    return assignmentDayBinding(assignment, dayId);
  }

  final identities = StreamController<AccountIdentity?>.broadcast();
  final members = <CoachingMembership>[];
  int issued = 0;
  bool revoked = false;
  bool cancelled = false;
  bool failHistory = false;
  Completer<void>? holdHistory;
  final sharedWorkout = WorkoutSession(
    id: 'ef' * 16,
    startedAt: DateTime(2026, 1, 1, 10),
    completedAt: DateTime(2026, 1, 1, 11),
    exercises: [
      WorkoutExercise(
        exerciseId: 'bench-press',
        exerciseName: 'Synthetic shared Bench press',
        sets: [const WorkoutSet(id: 'set1', weightKg: 60, repetitions: 8.5)],
      ),
    ],
  );

  @override
  Stream<AccountIdentity?> watchIdentity() => identities.stream;
  void emit(String? value) {
    uid = value;
    identities.add(
      value == null
          ? null
          : (uid: value, email: '$value@example.test', verified: true),
    );
  }

  @override
  Future<TrainerRoster> readRoster(
    String uid,
    void Function() check, {
    required bool includeClients,
  }) async {
    check();
    return TrainerRoster(
      available: true,
      trainer: uid == 'A',
      coachingAvailable: uid == 'A',
      clients: uid == 'A' && includeClients ? [_profile] : [],
    );
  }

  @override
  Future<void> enableTrainer(String uid, void Function() check) async {
    check();
  }

  @override
  Future<bool> saveClient(
    String uid,
    ClientProfile? base,
    ClientProfile proposed,
    void Function() check,
  ) async {
    check();
    return true;
  }

  @override
  Future<bool> linkCapability(String uid, void Function() check) async {
    check();
    return uid != 'C';
  }

  @override
  Future<CoachingLinkStatus> trainerLinkStatus(
    String trainerUid,
    String clientId,
    void Function() check,
  ) async {
    check();
    return revoked
        ? CoachingLinkStatus.revoked
        : members.isNotEmpty
        ? CoachingLinkStatus.linked
        : CoachingLinkStatus.unlinked;
  }

  CoachingInvitation get invitation => CoachingInvitation(
    token: _token,
    trainerUid: 'A',
    clientId: _profile.id,
    expiresAt: DateTime(2026, 12, 31),
  );
  @override
  Future<CoachingInvitation> issueInvitation(
    String trainerUid,
    String clientId,
    void Function() check,
  ) async {
    check();
    expect(trainerUid, 'A');
    expect(clientId, _profile.id);
    issued++;
    return invitation;
  }

  @override
  Future<void> cancelInvitation(
    String trainerUid,
    String token,
    void Function() check,
  ) async {
    check();
    cancelled = true;
  }

  @override
  Future<CoachingInvitation> previewInvitation(
    String clientUid,
    String token,
    void Function() check,
  ) async {
    check();
    if (token != _token || clientUid != 'B' || cancelled) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    return invitation;
  }

  @override
  Future<CoachingMembership> claimInvitation(
    String clientUid,
    CoachingInvitation invitation,
    void Function() check,
  ) async {
    check();
    expect(clientUid, 'B');
    final member = CoachingMembership(
      token: invitation.token,
      clientUid: clientUid,
      trainerUid: invitation.trainerUid,
      clientId: invitation.clientId,
      linkedAt: DateTime(2026, 1, 2),
    );
    members.add(member);
    return member;
  }

  @override
  Future<List<CoachingMembership>> memberships(
    String uid,
    void Function() check,
  ) async {
    check();
    return members.where((m) => m.clientUid == uid).toList();
  }

  @override
  Future<SharedCoachingHistory> sharedHistory(
    String uid,
    CoachingMembership member,
    void Function() check,
  ) async {
    check();
    expect(uid, 'B');
    await holdHistory?.future;
    check();
    if (failHistory) throw const BackendFailure(BackendFailureKind.network);
    return (
      membership: member,
      revoked: revoked,
      workouts: [sharedWorkout],
      measurements: [
        HealthRecord.body(id: '12' * 16, date: '2026-01-01', weightKg: 85.5),
        HealthRecord.fitness(
          id: '34' * 16,
          date: '2026-01-01',
          testName: 'KF1',
          maxSpeedKmh: 16,
        ),
      ],
      healthAvailable: true,
      unreadableRecords: 0,
    );
  }

  @override
  Future<void> revokeCoaching(
    String uid,
    CoachingMembership membership,
    void Function() check,
  ) async {
    check();
    expect(uid, 'B');
    revoked = true;
  }
}
