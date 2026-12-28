import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:gymlog/core/backend.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/profile/registration_role.dart';
import 'package:gymlog/features/trainer/trainer_roster.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_controller.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_workout_store.dart';
import 'support/memory_registration_role_store.dart';
import 'widget_test.dart' show input, tapVisible;
import 'workout_sync_test.dart' show FakeAccounts, FakeRemote;

void main() {
  test(
    'private profile round trip preserves stable identity and optional fields',
    () {
      final profile = ClientProfile(id: 'a' * 32, name: 'Synthetic client');
      final decoded = ClientProfile.fromWire(
        profile.toWire('A'),
        uid: 'A',
        id: profile.id,
      );
      expect(decoded.sameAs(profile), isTrue);
      expect(decoded.contact, isNull);
      expect(decoded.notes, isNull);
      for (final fields in [
        {'name': ' Synthetic client '},
        {'contact': '   '},
        {'notes': ' Example '},
        {'name': '\u00a0Name'},
        {'contact': 'Contact\t'},
        {'notes': 'Notes\u2028'},
        {'contact': '\ufeffContact'},
      ]) {
        expect(
          () => ClientProfile.fromWire(
            {...profile.toWire('A'), ...fields},
            uid: 'A',
            id: profile.id,
          ),
          throwsFormatException,
        );
      }
      final croatian = ClientProfile(
        id: profile.id,
        name: 'Željko Čćđšž',
        contact: 'Kontakt 123',
        notes: 'Prvi red\nDrugi red',
      );
      expect(
        ClientProfile.fromWire(
          croatian.toWire('A'),
          uid: 'A',
          id: profile.id,
        ).sameAs(croatian),
        isTrue,
      );
      expect(ClientProfile(id: profile.id, name: '😀' * 60).name.length, 120);
      expect(
        () => ClientProfile(id: profile.id, name: '😀' * 61),
        throwsFormatException,
      );
      expect(
        () => ClientProfile.fromWire(
          profile.toWire('A'),
          uid: 'B',
          id: profile.id,
        ),
        throwsFormatException,
      );
      expect(
        () => ClientProfile.fromWire(
          {...profile.toWire('A'), 'linkedUid': 'B'},
          uid: 'A',
          id: profile.id,
        ),
        throwsFormatException,
      );
      expect(
        () => ClientProfile(id: 'a' * 32, name: ' '),
        throwsFormatException,
      );
    },
  );

  testWidgets(
    'Trainer opts in, creates client without account, edits and archives; switch hides roster',
    (tester) async {
      final auth = _RosterAccounts();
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
      auth.activate('A');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Profil'));
      expect(auth.fullReads, 0);
      await tapVisible(tester, find.text('Registriraj se kao trener'));
      expect(auth.roles, {'A'});
      await tapVisible(tester, find.text('Dodaj klijenta'));
      await tester.enterText(input('Ime klijenta'), 'Synthetic A');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Spremi klijenta'));
      final original = auth.data['A']!.values.single;
      expect(original.name, 'Synthetic A');
      expect(original.contact, isNull);
      expect(original.notes, isNull);
      expect(find.text('Synthetic A'), findsOneWidget);
      await tapVisible(tester, find.text('Synthetic A'));
      await tester.enterText(input('Ime klijenta'), 'Edited synthetic A');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Spremi klijenta'));
      expect(auth.data['A']!.values.single.id, original.id);
      expect(auth.data['A']!.values.single.revision, 1);
      await tapVisible(tester, find.byTooltip('Arhiviraj klijenta'));
      expect(auth.data['A']!.values.single.archived, isTrue);
      expect(find.text('Edited synthetic A'), findsNothing);
      await tapVisible(tester, find.text('Arhivirani klijenti'));
      expect(find.text('Edited synthetic A'), findsOneWidget);
      await tapVisible(tester, find.byTooltip('Vrati klijenta'));
      expect(auth.data['A']!.values.single.archived, isFalse);
      await tapVisible(tester, find.text('Arhivirani klijenti'));
      await tapVisible(tester, find.text('Edited synthetic A'));
      await tester.enterText(input('Ime klijenta'), 'Unsaved A');
      auth.activate('B');
      await tester.pumpAndSettle();
      expect(find.text('Unsaved A'), findsNothing);
      expect(find.text('Edited synthetic A'), findsNothing);
      expect(find.text('Registriraj se kao trener'), findsOneWidget);
      final previousReads = auth.fullReads;
      auth.activate('A');
      await tester.pumpAndSettle();
      expect(find.text('Klijenti'), findsOneWidget);
      expect(find.text('Edited synthetic A'), findsNothing);
      expect(
        auth.fullReads,
        previousReads,
        reason: 'Opening Profile must not fetch the roster while collapsed',
      );
      await tapVisible(tester, find.text('Klijenti'));
      expect(auth.fullReads, previousReads + 1);
      expect(find.text('Edited synthetic A'), findsOneWidget);
      expect(auth.data['B'], isNull);
      expect(auth.data['A']!.values.single.name, 'Edited synthetic A');
      // Deliberately hold an A list response, switch accounts before it
      // finishes, and ensure the old private subtree never reappears.
      await tapVisible(tester, find.text('Klijenti'));
      auth.holdRoster = Completer<void>();
      await tester.ensureVisible(find.text('Klijenti'));
      await tester.tap(find.text('Klijenti'));
      await tester.pump();
      await tester.pump();
      expect(auth.fullReads, previousReads + 2);
      auth.activate('B');
      await tester.pumpAndSettle();
      auth.holdRoster!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Edited synthetic A'), findsNothing);
      expect(find.text('Registriraj se kao trener'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Trainer registration waits for verified admission of the exact UID',
    (tester) async {
      final auth = _RosterAccounts()..verificationSent = false;
      addTearDown(auth.identities.close);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final prefs = MemoryRegistrationRoleStore();
      final stores = <String, MemoryWorkoutStore>{};
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationRoleStoreProvider.overrideWithValue(prefs),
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
      auth.identities.add(null);
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Profil'));
      await tapVisible(tester, find.text('Nastavi lokalno'));
      await tapVisible(tester, find.text('Trening'));
      await tapVisible(tester, find.text('Započni trening'));
      await tapVisible(tester, find.text('Dodaj vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Čučanj'));
      await tapVisible(tester, find.text('Potvrdi odabir (1)'));
      final local = stores['local-only']!;
      final write = Completer<void>();
      local.holdWrites = write;
      await tester.enterText(input('kg'), '60,');
      await tester.pump();
      await tester.enterText(input('1'), '8,5');
      await tapVisible(tester, find.text('Profil'));
      await tapVisible(tester, find.text('Registriraj se'));
      await tester.enterText(input('Adresa e-pošte'), 'new@example.test');
      await tester.enterText(input('Lozinka'), 'cancelled-secret');
      await tester.enterText(input('Ponovi lozinku'), 'cancelled-secret');
      await tapVisible(tester, find.text('Već imam račun'));
      expect(
        tester.widget<TextField>(input('Lozinka')).controller!.text,
        isEmpty,
      );
      await tapVisible(tester, find.text('Registriraj se'));
      await tester.enterText(input('Lozinka'), 'synthetic-password');
      await tester.enterText(input('Ponovi lozinku'), 'synthetic-password');
      await tapVisible(tester, find.text('Osobni račun'));
      await tapVisible(tester, find.text('Trener').last);
      await tapVisible(tester, find.text('Izradi račun'));
      expect(auth.signups, 0);
      write.complete();
      await tester.pumpAndSettle();
      expect(auth.signups, 1);
      final saved = (await LocalWorkoutRepository(
        store: local,
      ).loadDraft()).draft!;
      expect(saved.compactInputs['cucanj']?.weight, '60,');
      expect(saved.session.exercises.single.sets.single.repetitions, 8.5);
      expect(auth.roles, isEmpty);
      final key = registrationRoleKey('emulator', 'demo-gymlog', 'new');
      expect(prefs.values[key], RegistrationRole.trainer);
      expect(find.text('Pošalji poveznicu za potvrdu'), findsOneWidget);
      auth.activate('B');
      await tester.pumpAndSettle();
      expect(auth.roles, isEmpty);
      expect(prefs.values[key], RegistrationRole.trainer);
      auth.admitted = false;
      auth.activate('new');
      await tester.pumpAndSettle();
      expect(auth.roles, isEmpty);
      auth.admitted = true;
      await tapVisible(tester, find.text('Pokušaj ponovno'));
      expect(auth.roles, {'new'});
      expect(prefs.values[key], isNull);
      expect(find.text('Klijenti'), findsOneWidget);
      await tapVisible(tester, find.text('Odjavi se'));
      expect(
        tester.widget<TextField>(input('Adresa e-pošte')).controller!.text,
        isEmpty,
      );
      expect(
        tester.widget<TextField>(input('Lozinka')).controller!.text,
        isEmpty,
      );
      expect(
        find.text('Račun je izrađen. Provjeri poveznicu za potvrdu e-pošte.'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Delayed creation holds transition and lost acknowledgement never infers trainer UID',
    (tester) async {
      final auth = _RosterAccounts()
        ..holdCreation = Completer<void>()
        ..lostCreationAck = true;
      final prefs = MemoryRegistrationRoleStore();
      addTearDown(auth.identities.close);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final stores = <String, MemoryWorkoutStore>{};
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationRoleStoreProvider.overrideWithValue(prefs),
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
      auth.identities.add(null);
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Profil'));
      await tapVisible(tester, find.text('Nastavi lokalno'));
      await tapVisible(tester, find.text('Registriraj se'));
      await tester.enterText(input('Adresa e-pošte'), 'late@example.test');
      await tester.enterText(input('Lozinka'), 'synthetic-password');
      await tester.enterText(input('Ponovi lozinku'), 'synthetic-password');
      await tapVisible(tester, find.text('Osobni račun'));
      await tapVisible(tester, find.text('Trener').last);
      await tapVisible(tester, find.text('Izradi račun'));
      expect(auth.signups, 1);
      await tester.pump(const Duration(seconds: 20));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(GymLog)),
      );
      expect(container.read(accountTransitionProvider), isNotNull);
      expect(auth.currentUid, isNull);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Izradi račun'),
            )
            .onPressed,
        isNull,
      );
      auth.holdCreation!.complete();
      await tester.pumpAndSettle();
      expect(container.read(accountTransitionProvider), isNull);
      expect(auth.currentUid, 'new');
      expect(prefs.values, isEmpty);
      expect(auth.roles, isEmpty);
      expect(find.text('Pošalji poveznicu za potvrdu'), findsOneWidget);
      auth.activate('B');
      await tester.pumpAndSettle();
      expect(auth.roles, isEmpty);
      await tapVisible(tester, find.text('Odjavi se'));
      expect(
        tester.widget<TextField>(input('Adresa e-pošte')).controller!.text,
        isEmpty,
      );
      expect(
        tester.widget<TextField>(input('Lozinka')).controller!.text,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

class _RosterAccounts extends FakeAccounts
    implements TrainerRosterSource, AccountRegistrationSource {
  final identities = StreamController<AccountIdentity?>.broadcast();
  final roles = <String>{};
  bool verified = true;
  bool admitted = true;
  bool verificationSent = true;
  int signups = 0;
  Completer<void>? holdCreation;
  bool lostCreationAck = false;
  @override
  Future<void> signOut() async {
    uid = null;
    identities.add(null);
  }

  @override
  Future<RegistrationResult> createAccount(
    String email,
    String password,
  ) async {
    signups++;
    await holdCreation?.future;
    uid = 'new';
    verified = false;
    identities.add((uid: 'new', email: email, verified: false));
    if (lostCreationAck) throw const BackendFailure(BackendFailureKind.network);
    return (uid: 'new', verificationSent: verificationSent);
  }

  @override
  Future<bool> fetchAdmission(String uid) async => admitted;
  @override
  Future<AccountIdentity> refreshIdentity(String uid) async =>
      (uid: uid, email: '$uid@example.test', verified: verified);

  int fullReads = 0;
  Completer<void>? holdRoster;
  final data = <String, Map<String, ClientProfile>>{};

  @override
  Stream<AccountIdentity?> watchIdentity() => identities.stream;

  void activate(String id) {
    verified = true;
    uid = id;
    identities.add((uid: id, email: '$id@example.test', verified: true));
  }

  @override
  Future<TrainerRoster> readRoster(
    String uid,
    void Function() check, {
    required bool includeClients,
  }) async {
    check();
    if (includeClients && roles.contains(uid)) {
      fullReads++;
      await holdRoster?.future;
      check();
    }
    return TrainerRoster(
      available: true,
      trainer: roles.contains(uid),
      clients: includeClients ? data[uid]?.values.toList() ?? [] : [],
    );
  }

  @override
  Future<void> enableTrainer(String uid, void Function() check) async {
    check();
    roles.add(uid);
  }

  @override
  Future<bool> saveClient(
    String uid,
    ClientProfile? base,
    ClientProfile proposed,
    void Function() check,
  ) async {
    check();
    final rows = data.putIfAbsent(uid, () => {});
    if (base != null && !(rows[base.id]?.sameAs(base) ?? false)) return false;
    rows[proposed.id] = proposed;
    return true;
  }
}
