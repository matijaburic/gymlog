import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:gymlog/features/programs/template_store.dart';
import 'package:gymlog/features/programs/program_store.dart';
import 'package:gymlog/features/programs/workout_template.dart';
import 'package:gymlog/features/workout/workout_session.dart';
import 'package:gymlog/core/backend.dart';
import 'package:gymlog/features/health/health_record.dart';
import 'package:gymlog/features/health/health_store.dart';
import 'package:gymlog/features/health/health_sync.dart';
import 'package:gymlog/features/progress/progress_chart.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/sync/sync_backend.dart';
import 'package:gymlog/features/sync/workout_sync.dart';
import 'package:gymlog/features/trainer/coaching_subject.dart';
import 'package:gymlog/features/trainer/coaching_link.dart';
import 'package:gymlog/features/trainer/personal_workout_sharing.dart';
import 'package:gymlog/features/trainer/personal_workout_share_dialog.dart';
import 'package:gymlog/features/trainer/trainer_roster.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/custom_catalog_store.dart';
import 'package:gymlog/features/workout/custom_exercise.dart';
import 'package:gymlog/features/workout/exercise.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'health_records_test.dart' show TestHealthRemote;
import 'support/memory_workout_store.dart';
import 'support/memory_registration_role_store.dart';

import 'package:gymlog/features/profile/registration_role.dart';

import 'widget_test.dart' show input, tapVisible;
import 'workout_sync_test.dart' show FakeAccounts, FakeRemote;

const _env = 'emulator';
const _project = 'demo-gymlog';
final _a = ClientProfile(id: 'a' * 32, name: 'Synthetic client A');
final _b = ClientProfile(
  id: 'b' * 32,
  name: 'Synthetic client B with an intentionally long name for narrow phone layouts',
);

Finder _clientHeading(String name) => find.byWidgetPredicate(
  (widget) =>
      widget is Text &&
      widget.key == const ValueKey('active-coaching-client-name') &&
      widget.data == name,
);

void main() {
  test('coaching storage keys cannot collide with personal or other actors/clients', () {
    final subject = CoachingSubject(
      trainerUid: 'trainer',
      clientId: _a.id,
      name: _a.name,
    );
    final second = CoachingSubject(
      trainerUid: 'trainer',
      clientId: _b.id,
      name: _b.name,
    );
    final otherTrainer = CoachingSubject(
      trainerUid: 'other',
      clientId: _a.id,
      name: _a.name,
    );
    final keys = {
      accountStorageKey(_env, _project, 'trainer'),
      subject.scopeKey(_env, _project),
      second.scopeKey(_env, _project),
      otherTrainer.scopeKey(_env, _project),
      subject.scopeKey('firebase', _project),
      subject.scopeKey(_env, 'other-project'),
      healthStorageKey(_env, _project, 'trainer'),
      'health-v1:${subject.scopeKey(_env, _project)}',
    };
    expect(keys.length, 8);
    expect(
      () => CoachingSubject(
        trainerUid: 'trainer',
        clientId: '../personal',
        name: 'Synthetic',
      ),
      throwsFormatException,
    );
  });

  testWidgets(
    'Real editor, previous workout, health and personal draft remain subject isolated',
    (tester) async {
      final auth = _Auth();
      final personal = _Remote();
      final stores = <String, MemoryWorkoutStore>{};
      await _open(tester, auth, personal, stores);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(GymLog)),
      );
      await _nav(tester, 'Trening');
      await _startBench(tester);
      await tester.enterText(input('kg'), '40');
      await tester.enterText(input('1'), '6');
      await tester.pumpAndSettle();
      final personalKey = accountStorageKey(_env, _project, 'A');
      final originalDraft = await stores[personalKey]!.readDraft();

      await _choose(tester, _a);
      expect(_clientHeading(_a.name), findsOneWidget);
      expect(find.text('Klijent'), findsOneWidget);
      final name = tester.widget<Text>(
        find.byKey(const ValueKey('active-coaching-client-name')),
      );
      final nameTheme = Theme.of(
        tester.element(
          find.byKey(const ValueKey('active-coaching-client-name')),
        ),
      );
      expect(name.style?.fontWeight, FontWeight.w800);
      expect(name.style?.color, nameTheme.colorScheme.primary);
      expect(name.style?.fontSize, greaterThan(18));
      expect(find.text('Započni trening'), findsOneWidget);
      final accessA = container.read(workoutAccessProvider)!;
      final keyA = accessA.coaching!.scopeKey(_env, _project);
      expect(accessA.uid, 'A'); // Auth actor never becomes a client ID.
      await _startBench(tester);
      await tester.enterText(input('kg'), '65');
      await tester.enterText(input('1'), '5,5');
      await tester.enterText(input('2'), '7');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Završi trening'));
      final historyA = await LocalWorkoutRepository(store: stores[keyA])
          .loadHistory();
      expect(
        historyA.single.exercises.single.sets.map((set) => set.repetitions),
        [5.5, 7],
      );
      expect(historyA.single.exercises.single.sets.first.weightKg, 65);
      expect(
        auth.remotes[_a.id]!.data['A']!.values.single!.id,
        historyA.single.id,
      );
      expect(personal.data['A']?.isNotEmpty ?? false, isFalse);
      expect(await stores[personalKey]!.readDraft(), originalDraft);

      await _nav(tester, 'Napredak');
      await tapVisible(tester, find.text('Odaberi vježbu'));
      await tester.enterText(input('Pretraži vježbe'), 'Bench press');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const ValueKey('bench-press')));
      expect(find.text('65 kg · 12,5 pon. ukupno'), findsOneWidget);
      final chart = tester.widget<ProgressChart>(
        find.byWidgetPredicate((w) => w is ProgressChart && w.repetitions),
      );
      expect(chart.points.single.totalRepetitions, 12.5);
      await tapVisible(tester, find.text('Mjerenja'));
      await tapVisible(tester, find.text('Dodaj mjerenje'));
      await tester.enterText(input('Tjelesna težina (kg)'), '82,5');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Spremi zapis'));
      expect(
        auth.remotes[_a.id]!.health.data['A']!.values.single!.number(
          'weightKg',
        ),
        82.5,
      );
      expect(stores.containsKey('health-v1:$keyA'), isTrue);
      expect(personal.health.data['A'], isNull);

      await tapVisible(
        tester,
        find.byKey(const ValueKey('coaching-return-personal')),
      );
      await _nav(tester, 'Trening');
      expect(tester.widget<TextField>(input('kg')).controller!.text, '40');
      expect(tester.widget<TextField>(input('1')).controller!.text, '6');
      expect(accessA.closed, isTrue);

      await _choose(tester, _b);
      expect(_clientHeading(_b.name), findsOneWidget);
      expect(tester.getSize(_clientHeading(_b.name)).height, greaterThan(30));
      expect(tester.takeException(), isNull);
      final accessB = container.read(workoutAccessProvider)!;
      final keyB = accessB.coaching!.scopeKey(_env, _project);
      expect(keyB, isNot(keyA));
      await _startBench(tester);
      expect(tester.widget<TextField>(input('kg')).controller!.text, isEmpty);
      expect(tester.widget<TextField>(input('1')).controller!.text, isEmpty);
      await tester.enterText(input('kg'), '55');
      await tester.enterText(input('1'), '9');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Završi trening'));
      final historyB = await LocalWorkoutRepository(store: stores[keyB])
          .loadHistory();
      expect(historyB.single.exercises.single.sets.single.repetitions, 9);
      expect(
        auth.remotes[_b.id]!.data['A']!.values.single!.id,
        historyB.single.id,
      );
      await _nav(tester, 'Napredak');
      await tapVisible(tester, find.text('Mjerenja'));
      expect(find.text('Zadnje mjerenje: 82,5 kg'), findsNothing);
      expect(auth.remotes[_b.id]!.health.data['A'], isNull);

      // A fresh device has an empty coaching data store. Reopening the exact
      // subject recovers its remote workout (not B's or personal data).
      stores.remove(keyA);
      stores.remove('health-v1:$keyA');
      await _choose(tester, _a);
      expect(accessB.closed, isTrue);
      expect(_clientHeading(_a.name), findsOneWidget);
      await _startBench(tester);
      expect(tester.widget<TextField>(input('kg')).controller!.text, '65');
      expect(tester.widget<TextField>(input('1')).controller!.text, '5,5');
      expect(tester.widget<TextField>(input('2')).controller!.text, '7');
      await _nav(tester, 'Napredak');
      await tapVisible(tester, find.text('Mjerenja'));
      expect(find.text('Zadnje mjerenje: 82,5 kg'), findsOneWidget);
      await _nav(tester, 'Trening');
      final activeA = container.read(workoutAccessProvider)!;
      auth.emit('B');
      await tester.pumpAndSettle();
      expect(activeA.closed, isTrue);
      expect(_clientHeading(_a.name), findsNothing);
      expect(input('kg'), findsNothing);
      expect(container.read(coachingWorkspaceProvider), isNull);
      expect(await stores[personalKey]!.readDraft(), originalDraft);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Failed subject authorization hides only the coaching scope, never silently falls back',
    (tester) async {
      final auth = _Auth();
      final personal = _Remote();
      final stores = <String, MemoryWorkoutStore>{};
      await _open(tester, auth, personal, stores);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(GymLog)),
      );
      final own = container.read(personalWorkoutAccessProvider)!;
      await _choose(tester, _a);
      final access = container.read(workoutAccessProvider)!;
      auth.remotes[_a.id]!.denied = true;
      final sync = container.read(workoutSyncProvider)!;
      await sync.request(reconcile: true, deliberate: true);
      await tester.pumpAndSettle();
      expect(access.closed, isTrue);
      expect(container.read(workoutAccessProvider), isNull);
      expect(container.read(personalWorkoutAccessProvider), same(own));
      expect(own.closed, isFalse);
      expect(
        find.text('Klijentski radni prostor nije dostupan'),
        findsOneWidget,
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey('coaching-return-personal')),
      );
      expect(container.read(workoutAccessProvider), same(own));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'A delayed coaching authorization cannot open under another account',
    (tester) async {
      final auth = _Auth();
      final personal = _Remote();
      final stores = <String, MemoryWorkoutStore>{};
      await _open(tester, auth, personal, stores);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(GymLog)),
      );
      auth.holdOpen = Completer<void>();
      await _choose(tester, _a);
      expect(auth.openCalls, 1);
      auth.emit('B');
      await tester.pumpAndSettle();
      auth.holdOpen!.complete();
      await tester.pumpAndSettle();
      expect(container.read(coachingWorkspaceProvider), isNull);
      expect(container.read(workoutAccessProvider)?.uid, 'B');
      expect(auth.remotes, isEmpty);
      expect(_clientHeading(_a.name), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Client draft stays durable when admission refresh cannot reach server',
    (tester) async {
      final auth = _Auth();
      final personal = _Remote();
      final stores = <String, MemoryWorkoutStore>{};
      await _open(tester, auth, personal, stores);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(GymLog)),
      );
      await _choose(tester, _a);
      final selected = container.read(workoutAccessProvider)!;
      final key = selected.coaching!.scopeKey(_env, _project);
      await _startBench(tester);
      final held = Completer<void>();
      stores[key]!.holdWrites = held;
      await tester.enterText(input('kg'), '62,5');
      await tester.pump(); // First captured snapshot is blocked in storage.
      await tester.enterText(input('1'), '8,5');
      await tester.pump(); // Newer accepted snapshot waits behind it.
      auth.offline = true;
      await container.read(accountProvider.notifier).refresh(deliberate: true);
      await tester.pumpAndSettle();
      expect(container.read(accountProvider).status, AccountStatus.offline);
      expect(selected.closed, isTrue);
      expect(container.read(workoutAccessProvider), isNull);
      expect(
        find.text('Klijentski radni prostor nije dostupan'),
        findsOneWidget,
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey('coaching-return-personal')),
      );
      expect(container.read(workoutAccessProvider)?.coaching, isNull);
      expect(container.read(workoutAccessProvider)?.uid, 'A');
      auth.offline = false;
      await container.read(accountProvider.notifier).refresh(deliberate: true);
      await tester.pumpAndSettle();
      await _choose(tester, _a);
      // The new activation must not read the previous partial committed
      // draft while its retired controller still has an outstanding write.
      expect(container.read(workoutAccessProvider)?.coaching, isNull);
      held.complete();
      await tester.pumpAndSettle();
      expect(container.read(workoutAccessProvider)?.coaching?.clientId, _a.id);
      expect(tester.widget<TextField>(input('kg')).controller!.text, '62,5');
      expect(tester.widget<TextField>(input('1')).controller!.text, '8,5');
      final draft = await stores[key]!.readDraft();
      await _nav(tester, 'Profil');
      await tapVisible(tester, find.text('Odjavi se'));
      expect(container.read(coachingWorkspaceProvider), isNull);
      expect(container.read(workoutAccessProvider), isNull);
      expect(_clientHeading(_a.name), findsNothing);
      expect(await stores[key]!.readDraft(), draft);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Retired storage failure remains visible only to its actor and retries original draft',
    (tester) async {
      final auth = _Auth();
      final stores = <String, MemoryWorkoutStore>{};
      await _open(tester, auth, _Remote(), stores);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(GymLog)),
      );
      await _choose(tester, _a);
      final key = container.read(workoutAccessProvider)!.coachingKey!;
      final local = stores[key]!;
      await _startBench(tester);
      final held = Completer<void>();
      local.holdWrites = held;
      await tester.enterText(input('kg'), '62,5');
      await tester.pump();
      await tester.enterText(input('1'), '8,5');
      await tester.pump();
      auth.offline = true;
      await container.read(accountProvider.notifier).refresh(deliberate: true);
      await tester.pumpAndSettle();
      await tapVisible(
        tester,
        find.byKey(const ValueKey('coaching-return-personal')),
      );
      expect(container.read(workoutAccessProvider)?.coaching, isNull);
      expect(
        find.text('Spremaju se zadnji unosi klijentskog treninga.'),
        findsOneWidget,
      );
      local.failWrites = true;
      held.complete();
      await tester.pumpAndSettle();
      expect(
        find.text('Neki unosi klijentskog treninga nisu spremljeni.'),
        findsOneWidget,
      );
      auth.offline = false;
      auth.emit('B');
      await tester.pumpAndSettle();
      expect(container.read(workoutAccessProvider)?.uid, 'B');
      expect(
        find.text('Neki unosi klijentskog treninga nisu spremljeni.'),
        findsNothing,
      );
      auth.emit('A');
      await tester.pumpAndSettle();
      expect(
        find.text('Neki unosi klijentskog treninga nisu spremljeni.'),
        findsOneWidget,
      );
      final calls = auth.openCalls;
      local.failWrites = false;
      await tapVisible(tester, find.text('Pokušaj ponovno spremiti unose'));
      expect(
        find.text('Neki unosi klijentskog treninga nisu spremljeni.'),
        findsNothing,
      );
      expect(auth.openCalls, calls);
      final draft = (await LocalWorkoutRepository(
        store: local,
      ).loadDraft()).draft!;
      expect(
        draft.compactInputs[draft.session.exercises.single.exerciseId]?.weight,
        '62,5',
      );
      expect(draft.session.exercises.single.sets.single.repetitions, 8.5);
      expect(container.read(workoutAccessProvider)?.coaching, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Reopening waits for retired draft before fresh live subject authorization',
    (tester) async {
      final auth = _Auth();
      final stores = <String, MemoryWorkoutStore>{};
      await _open(tester, auth, _Remote(), stores);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(GymLog)),
      );
      await _choose(tester, _a);
      final key = container.read(workoutAccessProvider)!.coachingKey!;
      await _startBench(tester);
      final held = Completer<void>();
      stores[key]!.holdWrites = held;
      await tester.enterText(input('1'), '8,5');
      await tester.pump();
      auth.offline = true;
      await container.read(accountProvider.notifier).refresh(deliberate: true);
      await tester.pumpAndSettle();
      await tapVisible(
        tester,
        find.byKey(const ValueKey('coaching-return-personal')),
      );
      auth.offline = false;
      await container.read(accountProvider.notifier).refresh(deliberate: true);
      await tester.pumpAndSettle();
      final calls = auth.openCalls;
      await _choose(tester, _a);
      expect(
        auth.openCalls,
        calls,
        reason: 'Authorization must not start before pending local drain',
      );
      auth.deniedSubjects.add(_a.id);
      held.complete();
      await tester.pumpAndSettle();
      expect(auth.openCalls, calls + 1);
      expect(container.read(workoutAccessProvider)?.coaching, isNull);
      expect(_clientHeading(_a.name), findsNothing);
      final draft = (await LocalWorkoutRepository(
        store: stores[key]!,
      ).loadDraft()).draft!;
      expect(draft.session.exercises.single.sets.single.repetitions, 8.5);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Denied reopen revokes exact active subject, not a different client',
    (tester) async {
      final auth = _Auth();
      final personal = _Remote();
      final stores = <String, MemoryWorkoutStore>{};
      await _open(tester, auth, personal, stores);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(GymLog)),
      );
      await _choose(tester, _a);
      final access = container.read(workoutAccessProvider)!;
      auth.deniedSubjects.add(_b.id);
      await _choose(tester, _b);
      expect(container.read(workoutAccessProvider), same(access));
      expect(access.closed, isFalse);
      auth.deniedSubjects.add(_a.id);
      await _choose(tester, _a);
      expect(access.closed, isTrue);
      expect(container.read(workoutAccessProvider), isNull);
      expect(
        find.text('Klijentski radni prostor nije dostupan'),
        findsOneWidget,
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey('coaching-return-personal')),
      );
      expect(container.read(workoutAccessProvider)?.coaching, isNull);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('historical import goes only to the selected coaching client', (
    tester,
  ) async {
    final auth = _Auth()..customEnabled = true;
    final personal = _Remote();
    final stores = <String, MemoryWorkoutStore>{};
    await _open(tester, auth, personal, stores);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(GymLog)),
    );
    await _choose(tester, _a);
    final selected = container.read(workoutAccessProvider)!;
    final key = selected.coaching!.scopeKey(_env, _project);
    await _nav(tester, 'Povijest');
    await tapVisible(tester, find.text('Uvezi treninge'));
    expect(find.text('Odredište: ${_a.name}'), findsOneWidget);
    await tester.enterText(
      input('Popis treninga'),
      '14.10.2020.\nBench press 40x8;7.5\nSynthetic client press 22x8',
    );
    await tapVisible(tester, find.text('Pripremi pregled'));
    await tapVisible(tester, find.text('Ispravi / odaberi vježbu').last);
    await tapVisible(tester, find.text('Dodaj novu vježbu'));
    await tapVisible(
      tester,
      find.byKey(const ValueKey('import-measurement-profile')),
    );
    await tapVisible(tester, find.text('Snaga (kg i ponavljanja)').last);
    await tapVisible(tester, find.byKey(const ValueKey('import-muscle-group')));
    await tapVisible(tester, find.text('Prsa').last);
    await tapVisible(tester, find.text('Primijeni ispravak'));
    expect(auth.customDefinitions, isEmpty);
    await tapVisible(tester, find.text('Nastavi na potvrdu'));
    await tapVisible(tester, find.text('Potvrdi uvoz'));
    final history = await LocalWorkoutRepository(store: stores[key])
        .loadHistory();
    expect(history.single.exercises.first.sets.map((s) => s.repetitions), [
      8,
      7.5,
    ]);
    expect(auth.customDefinitions.keys, ['A']);
    expect(
      auth.customDefinitions['A']!.values.single.name,
      'Synthetic client press',
    );
    expect(
      history.single.exercises.last.exerciseName,
      'Synthetic client press',
    );
    expect(personal.data['A']?.isNotEmpty ?? false, isFalse);
    expect(
      auth.remotes[_a.id]!.data['A']!.values.single!.id,
      history.single.id,
    );
    expect(
      await stores[accountStorageKey(_env, _project, 'A')]!.readRecords(),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'account change during import preview hides data and writes nothing',
    (tester) async {
      final auth = _Auth();
      final personal = _Remote();
      final stores = <String, MemoryWorkoutStore>{};
      await _open(tester, auth, personal, stores);
      await _choose(tester, _a);
      await _nav(tester, 'Povijest');
      await tapVisible(tester, find.text('Uvezi treninge'));
      await tester.enterText(
        input('Popis treninga'),
        '14.10.2020.\nBench press 40x8',
      );
      await tapVisible(tester, find.text('Pripremi pregled'));
      await tapVisible(tester, find.text('Nastavi na potvrdu'));
      auth.emit('B');
      await tester.pumpAndSettle();
      // Router may dismiss the modal entirely after account replacement.
      expect(find.text('Bench press 40x8'), findsNothing);
      expect(find.text('Potvrdi uvoz'), findsNothing);
      expect(find.text('Odredište: ${_a.name}'), findsNothing);
      for (final store in stores.values) {
        expect(await store.readRecords(), isEmpty);
      }
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'coach assigns two planned days and only actual client result completes a day',
    (tester) async {
      final auth = _Auth();
      final personal = _Remote();
      final stores = <String, MemoryWorkoutStore>{};
      await _open(tester, auth, personal, stores);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(GymLog)),
      );
      final templateStorage = stores.putIfAbsent(
        templateStorageKey(_env, _project, 'A'),
        MemoryWorkoutStore.new,
      );
      await TemplateStore(templateStorage, () {}).save(
        WorkoutTemplate(
          id: 'template',
          name: 'Synthetic bench day',
          exercises: [
            WorkoutExercise(
              exerciseId: 'bench-press',
              exerciseName: 'Bench press',
              sets: const [
                WorkoutSet(id: 'plan', weightKg: 60, repetitions: 7.5),
              ],
            ),
          ],
        ),
      );
      await _nav(tester, 'Profil');
      await tapVisible(tester, find.text('Moji programi'));
      await tapVisible(tester, find.text('Novi program'));
      await tester.enterText(input('Naziv programa'), 'Synthetic program');
      await tapVisible(tester, find.text('Dodaj dan: Synthetic bench day'));
      await tapVisible(tester, find.text('Dodaj dan: Synthetic bench day'));
      await tapVisible(tester, find.text('Spremi program'));
      await tapVisible(tester, find.byTooltip('Zatvori').last);
      await _choose(tester, _a);
      final selected = container.read(workoutAccessProvider)!;
      await _nav(tester, 'Trening');
      await tapVisible(tester, find.text('Programi treninga'));
      await tapVisible(tester, find.text('Dodijeli klijentu'));
      await tapVisible(tester, find.text('Dodijeli'));
      expect(find.text('0 / 2 završeno'), findsOneWidget);
      await tapVisible(tester, find.text('0 / 2 završeno'));
      await tapVisible(tester, find.text('Započni dan programa').first);
      expect(
        find.text('Predložak: Synthetic bench day · planirano'),
        findsOneWidget,
      );
      await tester.enterText(input('kg'), '55');
      await tester.enterText(input('1'), '6,5');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Završi trening'));
      final history = await LocalWorkoutRepository(
        store: stores[selected.coaching!.scopeKey(_env, _project)]!,
      ).loadHistory();
      expect(history.single.exercises.single.sets.single.repetitions, 6.5);
      await tapVisible(tester, find.text('Programi treninga'));
      expect(find.text('1 / 2 završeno'), findsOneWidget);
      await tapVisible(tester, find.byTooltip('Zatvori').last);
      final assignment = (await ProgramStore(
        stores[programsKey(_env, _project, 'A')]!,
        stores[assignmentsKey(_env, _project, 'A', _a.id)]!,
        trainerUid: 'A',
        clientId: _a.id,
        check: () {},
      ).assignments()).single;
      final blocked = assignment.workoutIds.values.singleWhere(
        (id) => id != history.single.id,
      );
      await selected.store.applyRecords({
        blocked: (
          expected: null,
          next: (payload: null, state: WorkoutSyncState.deleted, issue: null),
        ),
      });
      await tapVisible(tester, find.text('Programi treninga'));
      await tapVisible(tester, find.text('1 / 2 završeno'));
      expect(
        find.text('Trening nije dostupan (izbrisan ili u sukobu).'),
        findsOneWidget,
      );
      expect(find.text('Započni dan programa'), findsNothing);
      await tapVisible(tester, find.byTooltip('Zatvori').last);
      await _choose(tester, _b);
      await _nav(tester, 'Trening');
      await tapVisible(tester, find.text('Programi treninga'));
      expect(find.text('Nema dodijeljenih programa.'), findsOneWidget);
      expect(find.text('1 / 2 završeno'), findsNothing);
      expect(
        (await stores[assignmentsKey(_env, _project, 'A', _b.id)]!
            .readRecords()),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'discarding one coaching draft leaves personal and other clients untouched',
    (tester) async {
      final auth = _Auth();
      final personal = _Remote();
      final stores = <String, MemoryWorkoutStore>{};
      await _open(tester, auth, personal, stores);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(GymLog)),
      );
      await _nav(tester, 'Trening');
      await _startBench(tester);
      await tester.enterText(input('kg'), '55');
      await tester.enterText(input('1'), '6,5');
      await tester.pumpAndSettle();
      final own = stores[accountStorageKey(_env, _project, 'A')]!;
      final ownDraft = await own.readDraft();
      await _choose(tester, _b);
      final b = container.read(workoutAccessProvider)!.store;
      await _startBench(tester);
      await tester.enterText(input('kg'), '20');
      await tester.pumpAndSettle();
      final bDraft = await b.readDraft();
      await _choose(tester, _a);
      final a = container.read(workoutAccessProvider)!.store;
      await _startBench(tester);
      await tester.enterText(input('kg'), '32,5');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Odustani od treninga'));
      await tapVisible(
        tester,
        find.widgetWithText(FilledButton, 'Odustani od treninga'),
      );
      expect((await a.readDraft()).payload, isNull);
      expect(await own.readDraft(), ownDraft);
      expect(await b.readDraft(), bDraft);
      expect(await own.readRecords(), isEmpty);
      expect(await a.readRecords(), isEmpty);
      expect(await b.readRecords(), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'create a program day directly, preserve name and other days, never write actuals',
    (tester) async {
      final auth = _Auth();
      final personal = _Remote();
      final stores = <String, MemoryWorkoutStore>{};
      await _open(tester, auth, personal, stores);
      await _nav(tester, 'Profil');
      await tapVisible(tester, find.text('Moji programi'));
      await tapVisible(tester, find.text('Novi program'));
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Spremi program'),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(input('Naziv programa'), 'Synthetic multi-day');
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Spremi program'),
            )
            .onPressed,
        isNull,
      );
      for (final name in ['Day A', 'Day B']) {
        await tapVisible(tester, find.text('Složi novi dan treninga'));
        await tester.enterText(input('Naziv dana').last, name);
        await tapVisible(tester, find.text('Odaberi vježbe'));
        await tester.enterText(input('Pretraži vježbe'), 'Bench press');
        await tapVisible(tester, find.byKey(const ValueKey('bench-press')));
        await tapVisible(tester, find.text('Potvrdi odabir (1)'));
        await tester.enterText(input('kg').first, '45,5');
        await tester.enterText(input('Pon.').first, '7,5');
        await tapVisible(tester, find.text('Dodaj dan'));
        expect(
          tester.widget<TextField>(input('Naziv programa')).controller!.text,
          'Synthetic multi-day',
        );
      }
      await tapVisible(tester, find.text('Složi novi dan treninga'));
      await tester.enterText(input('Naziv dana').last, 'Cancelled day');
      await tapVisible(tester, find.byTooltip('Zatvori').last);
      await tapVisible(tester, find.text('Spremi program'));
      final saved = (await ProgramStore(
        stores[programsKey(_env, _project, 'A')]!,
        null,
        trainerUid: 'A',
        clientId: null,
        check: () {},
      ).programs()).single;
      expect(saved.name, 'Synthetic multi-day');
      expect(saved.days.map((d) => d.name), ['Day A', 'Day B']);
      expect(
        saved.days.first.plan.exercises.single.sets.first.repetitions,
        7.5,
      );
      expect(saved.days.last.plan.exercises.single.sets.first.weightKg, 45.5);
      expect(
        await TemplateStore(
          stores[templateStorageKey(_env, _project, 'A')]!,
          () {},
        ).read(),
        isEmpty,
      );
      expect(
        await stores[accountStorageKey(_env, _project, 'A')]!.readRecords(),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'personal completion offers private or exact trainer sharing, with historical bulk changes',
    (tester) async {
      final auth = _ShareAuth();
      final stores = <String, MemoryWorkoutStore>{};
      await _open(tester, auth, _Remote(), stores);
      await _nav(tester, 'Trening');
      await _startBench(tester);
      await tester.enterText(input('kg'), '50');
      await tester.enterText(input('1'), '8,5');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Završi trening'));
      await tapVisible(tester, find.text('Samo za mene'));
      expect(auth.sharedIds, isEmpty);
      final own = stores[accountStorageKey(_env, _project, 'A')]!;
      expect(await own.readRecords(), hasLength(1));
      await _startBench(tester);
      await tester.enterText(input('kg'), '55');
      await tester.enterText(input('1'), '9,5');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Završi trening'));
      await tapVisible(tester, find.text('Podijeli s trenerom'));
      expect(auth.sharedIds, hasLength(1));
      expect(await own.readRecords(), hasLength(2));
      await _nav(tester, 'Povijest');
      await tapVisible(tester, find.text('Podijeli postojeće treninge'));
      await tapVisible(tester, find.text('Odaberi sve'));
      await tapVisible(tester, find.text('Spremi dijeljenje'));
      expect(auth.sharedIds, hasLength(2));
      await tapVisible(tester, find.text('Podijeli postojeće treninge'));
      await tapVisible(tester, find.text('Poništi odabir'));
      await tapVisible(tester, find.text('Spremi dijeljenje'));
      expect(auth.sharedIds, isEmpty);
      expect(await own.readRecords(), hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'failed share keeps completed workout private until confirmed retry',
    (tester) async {
      final auth = _ShareAuth()..failSharing = true;
      final stores = <String, MemoryWorkoutStore>{};
      await _open(tester, auth, _Remote(), stores);
      await _nav(tester, 'Trening');
      await _startBench(tester);
      await tester.enterText(input('kg'), '50');
      await tester.enterText(input('1'), '8,5');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Završi trening'));
      await tapVisible(tester, find.text('Podijeli s trenerom'));
      expect(
        find.textContaining('Nisu potvrđene sve promjene'),
        findsOneWidget,
      );
      expect(find.text('Samo za mene'), findsNothing);
      expect(auth.sharedIds, isEmpty);
      final own = stores[accountStorageKey(_env, _project, 'A')]!;
      expect(await own.readRecords(), hasLength(1));
      auth.failSharing = false;
      await tapVisible(tester, find.text('Podijeli s trenerom'));
      expect(auth.sharedIds, hasLength(1));
      expect(await own.readRecords(), hasLength(1));
    },
  );

  testWidgets(
    'private choice rechecks concurrent share and requires explicit withdrawal',
    (tester) async {
      final auth = _ShareAuth();
      final stores = <String, MemoryWorkoutStore>{};
      await _open(tester, auth, _Remote(), stores);
      await _nav(tester, 'Trening');
      await _startBench(tester);
      await tester.enterText(input('kg'), '50');
      await tester.enterText(input('1'), '8,5');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Završi trening'));
      final own = stores[accountStorageKey(_env, _project, 'A')]!;
      auth.sharedIds.add((await own.readRecords()).keys.single);
      await tapVisible(tester, find.text('Samo za mene'));
      expect(find.textContaining('Trening je već podijeljen'), findsOneWidget);
      expect(auth.sharedIds, hasLength(1));
      await tapVisible(tester, find.text('Prestani dijeliti s ovim trenerom'));
      expect(auth.sharedIds, isEmpty);
      expect(await own.readRecords(), hasLength(1));
    },
  );

  testWidgets('disabled sharing permits historical withdrawal but not adding', (
    tester,
  ) async {
    final auth = _ShareAuth();
    final stores = <String, MemoryWorkoutStore>{};
    await _open(tester, auth, _Remote(), stores);
    await _nav(tester, 'Trening');
    await _startBench(tester);
    await tester.enterText(input('kg'), '50');
    await tester.enterText(input('1'), '8,5');
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Završi trening'));
    await tapVisible(tester, find.text('Podijeli s trenerom'));
    await _startBench(tester);
    await tester.enterText(input('kg'), '55');
    await tester.enterText(input('1'), '7');
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Završi trening'));
    await tapVisible(tester, find.text('Samo za mene'));
    auth.sharingAvailable = false;
    await _nav(tester, 'Povijest');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(GymLog)),
    );
    container.invalidate(
      personalShareTargetsProvider(container.read(workoutAccessProvider)!),
    );
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Upravljaj dijeljenjem treninga'));
    expect(find.textContaining('samo prestanak dijeljenja'), findsOneWidget);
    final boxes = tester
        .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
        .toList();
    expect(boxes.where((box) => box.value == false).single.onChanged, isNull);
    await tapVisible(tester, find.text('Poništi odabir'));
    await tapVisible(tester, find.text('Spremi dijeljenje'));
    expect(auth.sharedIds, isEmpty);
    expect(
      await stores[accountStorageKey(_env, _project, 'A')]!.readRecords(),
      hasLength(2),
    );
  });

  testWidgets(
    'multiple trainers require a recognizable label verified against the exact invitation code',
    (tester) async {
      final auth = _ShareAuth()..multiple = true;
      final stores = <String, MemoryWorkoutStore>{};
      await _open(tester, auth, _Remote(), stores);
      await _nav(tester, 'Trening');
      await _startBench(tester);
      await tester.enterText(input('kg'), '50');
      await tester.enterText(input('1'), '8,5');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Završi trening'));
      await tapVisible(tester, find.text('Povezivanje: 111111'));
      await tester.enterText(input('Ime trenera'), 'Synthetic first trainer');
      await tester.enterText(input('Cijeli kod pozivnice'), '0' * 32);
      await tapVisible(tester, find.text('Potvrdi trenera'));
      expect(find.textContaining('Provjeri ime trenera'), findsOneWidget);
      expect(auth.sharedIds, isEmpty);
      await tester.enterText(input('Cijeli kod pozivnice'), auth.member.token);
      await tapVisible(tester, find.text('Potvrdi trenera'));
      expect(find.text('Synthetic first trainer'), findsOneWidget);
      await tapVisible(tester, find.text('Podijeli s trenerom'));
      expect(auth.sharedIds, hasLength(1));
    },
  );

  testWidgets(
    'open progress picker drops shared-only custom name after refresh and background',
    (tester) async {
      final auth = _ShareAuth();
      final stores = <String, MemoryWorkoutStore>{};
      final custom = newCustomExercise(
        'Synthetic private exercise',
        MeasurementProfile.strength,
        MuscleGroup.arms,
      );
      final workout = WorkoutSession(
        id: 'd' * 32,
        startedAt: DateTime.utc(2026),
        completedAt: DateTime.utc(2026),
        exercises: [
          WorkoutExercise(
            exerciseId: custom.id,
            exerciseName: custom.name,
            sets: [
              const WorkoutSet(id: 'synthetic', weightKg: 12, repetitions: 8),
            ],
          ),
        ],
      );
      auth.coachRows = [SharedPersonalWorkout('synthetic-client', workout)];
      await _open(tester, auth, _Remote(), stores);
      await _choose(tester, _a);
      await _nav(tester, 'Napredak');
      await tapVisible(tester, find.text('Odaberi vježbu'));
      await tester.enterText(
        input('Pretraži vježbe'),
        'Synthetic private exercise',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(custom.id)), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(GymLog)),
      );
      auth.coachRows = [];
      container.invalidate(
        sharedPersonalHistoryProvider(container.read(workoutAccessProvider)!),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(custom.id)), findsNothing);
      auth.coachRows = [SharedPersonalWorkout('synthetic-client', workout)];
      container.invalidate(
        sharedPersonalHistoryProvider(container.read(workoutAccessProvider)!),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(custom.id)), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(custom.id)), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      auth.coachRows = [];
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(custom.id)), findsNothing);
    },
  );

  testWidgets(
    'trainer history and progress show shared actuals without writable coaching copies',
    (tester) async {
      final auth = _ShareAuth();
      final stores = <String, MemoryWorkoutStore>{};
      final workout = WorkoutSession(
        id: 'e' * 32,
        startedAt: DateTime.utc(2026, 9, 9),
        completedAt: DateTime.utc(2026, 9, 9),
        exercises: [
          WorkoutExercise(
            exerciseId: 'bench-press',
            exerciseName: 'Bench press',
            sets: [
              const WorkoutSet(id: 'synthetic', weightKg: 50, repetitions: 8.5),
            ],
          ),
        ],
      );
      auth.coachRows = [SharedPersonalWorkout('synthetic-client', workout)];
      await _open(tester, auth, _Remote(), stores);
      await _choose(tester, _a);
      await _nav(tester, 'Povijest');
      expect(find.text('Podijelio klijent'), findsOneWidget);
      await tapVisible(tester, find.text('Podijelio klijent'));
      expect(find.text('Uredi trening'), findsNothing);
      expect(find.text('Izbriši trening'), findsNothing);
      await _nav(tester, 'Napredak');
      await tapVisible(tester, find.text('Odaberi vježbu'));
      await tester.enterText(input('Pretraži vježbe'), 'Bench press');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const ValueKey('bench-press')));
      final chart = tester.widget<ProgressChart>(
        find.byWidgetPredicate((w) => w is ProgressChart && w.repetitions),
      );
      expect(chart.points.single.totalRepetitions, 8.5);
      expect(
        await stores[CoachingSubject.storageKey(_env, _project, 'A', _a.id)]!
            .readRecords(),
        isEmpty,
      );
      auth.coachRows = [];
      await tapVisible(tester, find.text('Osvježi podijeljene treninge'));
      expect(find.byType(ProgressChart), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _open(
  WidgetTester tester,
  _Auth auth,
  _Remote remote,
  Map<String, MemoryWorkoutStore> stores,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  addTearDown(auth.events.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        registrationRoleStoreProvider.overrideWithValue(
          MemoryRegistrationRoleStore(),
        ),
        backendBootstrapProvider.overrideWithValue((
          configured: true,
          backend: (
            environment: _env,
            project: _project,
            accounts: auth,
            workouts: remote,
          ),
        )),
        scopedStoreFactoryProvider.overrideWithValue(
          (key) => stores.putIfAbsent(
            key,
            () =>
                MemoryWorkoutStore()
                  ..completionState = WorkoutSyncState.pending,
          ),
        ),
      ],
      child: const GymLog(),
    ),
  );
  auth.emit('A');
  await tester.pumpAndSettle();
}

Future<void> _nav(WidgetTester tester, String label) => tapVisible(
  tester,
  find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
);

Future<void> _choose(WidgetTester tester, ClientProfile profile) async {
  await _nav(tester, 'Profil');
  if (find.widgetWithText(ListTile, profile.name).evaluate().isEmpty) {
    await tapVisible(tester, find.text('Klijenti'));
  }
  final row = find.widgetWithText(ListTile, profile.name);
  await tapVisible(
    tester,
    find.descendant(
      of: row,
      matching: find.byTooltip('Otvori treninge klijenta'),
    ),
  );
}

Future<void> _startBench(WidgetTester tester) async {
  await tapVisible(tester, find.text('Započni trening'));
  await tapVisible(tester, find.text('Dodaj vježbe'));
  await tester.enterText(input('Pretraži vježbe'), 'Bench press');
  await tester.pumpAndSettle();
  await tapVisible(
    tester,
    find.widgetWithText(CheckboxListTile, 'Bench press'),
  );
  await tapVisible(tester, find.text('Potvrdi odabir (1)'));
}

class _Auth extends FakeAccounts
    implements
        TrainerRosterSource,
        CoachingWorkspaceSource,
        CustomCatalogSource {
  final events = StreamController<AccountIdentity?>.broadcast();
  final remotes = <String, _Remote>{};
  Completer<void>? holdOpen;
  int openCalls = 0;
  bool offline = false;
  final deniedSubjects = <String>{};

  bool customEnabled = false;
  final customDefinitions = <String, Map<String, Exercise>>{};

  @override
  Future<List<Exercise>?> readCustomCatalog(
    String uid,
    void Function() check,
  ) async {
    check();
    if (uid != currentUid) {
      throw const BackendFailure(BackendFailureKind.session);
    }
    if (!customEnabled || uid != 'A') return null;
    return (customDefinitions[uid] ?? {}).values.toList();
  }

  @override
  Future<Exercise> createCustomExercise(
    String uid,
    Exercise proposed,
    void Function() check,
  ) async {
    check();
    if (uid != currentUid || uid != 'A' || !customEnabled) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    final definitions = customDefinitions.putIfAbsent(uid, () => {});
    final stored = definitions.putIfAbsent(
      customExerciseKey(proposed),
      () => proposed,
    );
    if (stored.id != proposed.id) throw const CustomExerciseConflict();
    return stored;
  }

  @override
  Future<AccountIdentity> refreshIdentity(String uid) async {
    if (offline) throw const BackendFailure(BackendFailureKind.network);
    return super.refreshIdentity(uid);
  }

  @override
  Stream<AccountIdentity?> watchIdentity() => events.stream;
  @override
  Future<void> signOut() async => emit(null);
  void emit(String? value) {
    uid = value;
    events.add(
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
      clients: uid == 'A' && includeClients ? [_a, _b] : [],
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
  ) async => false;
  @override
  Future<OpenCoachingSubject> openCoachingSubject(
    String trainerUid,
    String clientId,
    void Function() check,
  ) async {
    check();
    openCalls++;
    await holdOpen?.future;
    check();
    if (trainerUid != 'A' ||
        deniedSubjects.contains(clientId) ||
        (clientId != _a.id && clientId != _b.id)) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    final profile = clientId == _a.id ? _a : _b;
    return (
      subject: CoachingSubject(
        trainerUid: trainerUid,
        clientId: clientId,
        name: profile.name,
      ),
      remote: remotes.putIfAbsent(clientId, _Remote.new),
    );
  }
}

class _Remote extends FakeRemote implements RemoteHealthRecords {
  _Remote() {
    fractionalEnabled = true;
    advancedEnabled = true;
  }
  final health = TestHealthRemote()..enabled = true;
  @override
  Future<bool> healthCapability(String uid, void Function() check) =>
      health.healthCapability(uid, check);
  @override
  Future<HealthPage> healthPage(
    String uid,
    Object? cursor,
    void Function() check,
  ) => health.healthPage(uid, cursor, check);
  @override
  Future<UploadResult> uploadHealth(
    String uid,
    HealthRecord record,
    void Function() check,
  ) => health.uploadHealth(uid, record, check);
}

class _ShareAuth extends _Auth implements PersonalWorkoutShareSource {
  final sharedIds = <String>{};
  bool failSharing = false;
  List<SharedPersonalWorkout> coachRows = [];
  final member = CoachingMembership(
    token: '1' * 32,
    clientUid: 'A',
    trainerUid: 'B',
    clientId: '2' * 32,
    linkedAt: DateTime.utc(2026),
  );
  @override
  Future<bool> personalSharingEnabled(String uid, void Function() check) async {
    check();
    return uid == 'A';
  }

  @override
  Future<List<PersonalShareTarget>> personalShareTargets(
    String uid,
    void Function() check,
  ) async {
    check();
    return uid == 'A'
        ? [
            PersonalShareTarget(
              member,
              canCreate: sharingAvailable,
              label: names[member.token],
            ),
            if (multiple)
              PersonalShareTarget(
                otherMember,
                canCreate: sharingAvailable,
                label: names[otherMember.token],
              ),
          ]
        : [];
  }

  bool sharingAvailable = true;
  bool multiple = false;
  final names = <String, String>{};
  final otherMember = CoachingMembership(
    token: '3' * 32,
    clientUid: 'A',
    trainerUid: 'C',
    clientId: '4' * 32,
    linkedAt: DateTime.utc(2026),
  );
  @override
  Future<void> namePersonalShareTarget(
    CoachingMembership membership,
    String label,
    void Function() check,
  ) async {
    check();
    names[membership.token] = label;
  }

  @override
  Future<Set<String>> sharedPersonalIds(
    CoachingMembership membership,
    void Function() check,
  ) async {
    check();
    expect(membership.token, member.token);
    return {...sharedIds};
  }

  @override
  Future<void> setPersonalWorkoutShare(
    CoachingMembership membership,
    WorkoutSession workout,
    bool share,
    void Function() check,
  ) async {
    check();
    expect(membership.token, member.token);
    expect(workout.completedAt, isNotNull);
    if (failSharing) throw const BackendFailure(BackendFailureKind.network);
    if (share) {
      sharedIds.add(workout.id);
    } else {
      sharedIds.remove(workout.id);
    }
  }

  @override
  Future<List<SharedPersonalWorkout>> readSharedPersonalWorkouts(
    CoachingSubject subject,
    void Function() check,
  ) async {
    check();
    return subject.clientId == _a.id ? coachRows : [];
  }
}
