import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:gymlog/core/backend.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_workout_store.dart';
import 'widget_test.dart' show input, tapVisible;
import 'workout_sync_test.dart' show FakeAccounts, FakeRemote;

void main() {
  testWidgets('Profile sign-in drains coalesced local edits before auth', (
    tester,
  ) async {
    final auth = _DelayedAuth();
    final local = MemoryWorkoutStore();
    await _open(tester, auth, local: local);
    await tapVisible(tester, find.text('Nastavi lokalno'));
    await _startWorkout(tester);

    final writing = Completer<void>();
    local.holdWrites = writing;
    await tester.enterText(input('kg'), '60,');
    await tester.pump();
    await tester.enterText(input('1'), '12');
    await _profile(tester);
    await tapVisible(tester, find.text('Prijavi se'));
    expect(auth.signIns, 0);

    writing.complete();
    await tester.pumpAndSettle();
    expect(auth.signIns, 1);
    final saved = (await LocalWorkoutRepository(
      store: local,
    ).loadDraft()).draft!;
    expect(saved.compactInputs['cucanj']?.weight, '60,');
    expect(saved.session.exercises.single.sets.single.repetitions, 12);

    await tapVisible(tester, find.text('Trening'));
    expect(tester.widget<TextField>(input('1')).enabled, isFalse);
    auth.release.complete();
    await tester.pumpAndSettle();
    expect(find.text('Započni trening'), findsOneWidget);
    expect(find.text('Čučanj'), findsNothing);
  });

  for (final fails in [false, true]) {
    testWidgets(
      'Profile sign-out freezes the editor with auth failure $fails',
      (tester) async {
        final auth = _DelayedAuth()..fail = fails;
        final account = MemoryWorkoutStore();
        await _open(tester, auth, uid: 'A', account: account);
        await _startWorkout(tester);
        await tester.enterText(input('1'), '8');
        await tester.pumpAndSettle();
        final committed = await account.readDraft();

        await _profile(tester);
        await tapVisible(tester, find.text('Odjavi se'));
        expect(auth.signOuts, 1);
        await tapVisible(tester, find.text('Trening'));
        expect(tester.widget<TextField>(input('1')).enabled, isFalse);
        expect(find.text('Promjena računa u tijeku…'), findsOneWidget);

        auth.release.complete();
        await tester.pumpAndSettle();
        expect(await account.readDraft(), committed);
        if (fails) {
          expect(tester.widget<TextField>(input('1')).enabled, isTrue);
          await tester.enterText(input('1'), '9');
          await tester.pumpAndSettle();
          expect(
            (await account.readDraft()).revision,
            greaterThan(committed.revision),
          );
        } else {
          expect(input('1'), findsNothing);
        }
      },
    );
  }

  testWidgets('Failed save can cancel sign-in or discard only unsaved edits', (
    tester,
  ) async {
    final auth = _DelayedAuth();
    final local = MemoryWorkoutStore();
    await _open(tester, auth, local: local);
    await tapVisible(tester, find.text('Nastavi lokalno'));
    await _startWorkout(tester);
    await tester.enterText(input('1'), '7');
    await tester.pumpAndSettle();
    final committed = await local.readDraft();

    local.failWrites = true;
    await tester.enterText(input('1'), '8');
    await tester.pumpAndSettle();
    await _profile(tester);
    await tapVisible(tester, find.text('Prijavi se'));
    await tapVisible(tester, find.text('Odustani'));
    expect(auth.signIns, 0);
    expect(await local.readDraft(), committed);

    await tapVisible(tester, find.text('Trening'));
    expect(tester.widget<TextField>(input('1')).controller!.text, '8');
    expect(find.text('Promjena računa u tijeku…'), findsNothing);

    await _profile(tester);
    await tapVisible(tester, find.text('Prijavi se'));
    await tapVisible(tester, find.text('Odbaci nespremljene unose'));
    expect(auth.signIns, 1);
    auth.release.complete();
    await tester.pumpAndSettle();
    expect(await local.readDraft(), committed);
  });
}

Future<void> _open(
  WidgetTester tester,
  _DelayedAuth auth, {
  String? uid,
  MemoryWorkoutStore? local,
  MemoryWorkoutStore? account,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(430, 920);
  addTearDown(tester.view.reset);
  addTearDown(auth.identities.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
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
          (scope) => scope == 'local-only'
              ? local ?? MemoryWorkoutStore()
              : account ?? MemoryWorkoutStore(),
        ),
      ],
      child: const GymLog(),
    ),
  );
  auth.emit(uid);
  await tester.pumpAndSettle();
  await _profile(tester);
}

Future<void> _startWorkout(WidgetTester tester) async {
  await tapVisible(tester, find.text('Trening'));
  await tapVisible(tester, find.text('Započni trening'));
  await tapVisible(tester, find.text('Dodaj vježbe'));
  await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
  await tester.pumpAndSettle();
  await tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Čučanj'));
  await tapVisible(tester, find.text('Potvrdi odabir (1)'));
}

Future<void> _profile(WidgetTester tester) =>
    tapVisible(tester, find.text('Profil'));

class _DelayedAuth extends FakeAccounts {
  final release = Completer<void>();
  final identities = StreamController<AccountIdentity?>.broadcast();
  int signIns = 0;
  int signOuts = 0;
  bool fail = false;

  void emit(String? user) {
    uid = user;
    identities.add(
      user == null
          ? null
          : (uid: user, email: '$user@example.test', verified: true),
    );
  }

  @override
  Stream<AccountIdentity?> watchIdentity() => identities.stream;

  @override
  Future<void> signIn(String email, String password) async {
    signIns++;
    await release.future;
    emit('A');
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    await release.future;
    if (fail) throw const BackendFailure(BackendFailureKind.network);
    emit(null);
  }
}
