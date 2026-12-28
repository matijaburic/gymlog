import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:gymlog/core/backend.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/trainer/trainer_roster.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_controller.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_workout_store.dart';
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
}

class _RosterAccounts extends FakeAccounts implements TrainerRosterSource {
  final identities = StreamController<AccountIdentity?>.broadcast();
  final roles = <String>{};
  int fullReads = 0;
  Completer<void>? holdRoster;
  final data = <String, Map<String, ClientProfile>>{};

  @override
  Stream<AccountIdentity?> watchIdentity() => identities.stream;

  void activate(String id) {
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
