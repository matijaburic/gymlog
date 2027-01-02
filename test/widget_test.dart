import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/destination.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:gymlog/app/shell.dart';
import 'package:gymlog/features/workout/workout_controller.dart';
import 'package:gymlog/features/workout/workout_draft.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_session.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_workout_store.dart';

Finder input(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

Finder historyCell(String label) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics &&
      (widget.properties.label?.startsWith(label) ?? false),
);

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> openApp(
  WidgetTester tester,
  Size size, {
  MemoryWorkoutStore? store,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        workoutRepositoryProvider.overrideWithValue(
          LocalWorkoutRepository(store: store ?? MemoryWorkoutStore()),
        ),
      ],
      child: const GymLog(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // Match the actual application font for responsive name measurements.
    final font = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope.ttf'));
    await font.load();
  });

  testWidgets('Compact and detailed completion controls share local marks', (
    tester,
  ) async {
    final store = MemoryWorkoutStore();
    await openApp(tester, const Size(320, 844), store: store);
    await tapVisible(tester, find.text('Trening'));
    await tapVisible(tester, find.text('Započni trening'));
    await tapVisible(tester, find.text('Dodaj vježbe'));
    await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
    await tester.pumpAndSettle();
    await tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Čučanj'));
    await tapVisible(tester, find.text('Potvrdi odabir (1)'));
    Finder check(String label) => find.byKey(ValueKey(('completion', label)));
    final all = check('Označi cijelu vježbu · Čučanj');
    final one = check('Označi seriju 1 · Čučanj');
    final two = check('Označi seriju 2 · Čučanj');
    final four = check('Označi seriju 4 · Čučanj');
    expect(tester.widget<Checkbox>(one).onChanged, isNull);
    expect(tester.widget<Checkbox>(all).onChanged, isNull);
    await tester.enterText(input('kg'), '50');
    await tester.enterText(input('1'), '5,5');
    await tester.enterText(input('2'), '8');
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(four).onChanged, isNull);
    await tapVisible(tester, one);
    expect(tester.widget<Checkbox>(one).value, isTrue);
    expect(tester.widget<Checkbox>(all).value, isNull);
    await tapVisible(tester, all);
    expect(tester.widget<Checkbox>(all).value, isTrue);
    expect(tester.widget<Checkbox>(two).value, isTrue);
    await tapVisible(tester, find.byTooltip('Prikaži serije · Čučanj'));
    expect(tester.widget<Checkbox>(one).value, isTrue);
    await tapVisible(tester, two);
    expect(tester.widget<Checkbox>(all).value, isNull);
    await tapVisible(tester, find.byTooltip('Sakrij serije · Čučanj'));
    expect(tester.widget<Checkbox>(one).value, isTrue);
    expect(tester.widget<Checkbox>(two).value, isFalse);
    await tapVisible(tester, find.text('Profil'));
    await tapVisible(tester, find.text('Trening'));
    expect(tester.widget<Checkbox>(one).value, isTrue);
    expect(tester.widget<Checkbox>(two).value, isFalse);
    expect(
      (await LocalWorkoutRepository(
        store: store,
      ).loadDraft()).draft!.completedSetIds.length,
      1,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'History is date-only, compact and preserves every recorded set',
    (tester) async {
      final date = DateTime.utc(2026, 12, 21, 12);
      final session = WorkoutSession(
        id: 'synthetic-history',
        startedAt: date,
        completedAt: date,
        notes: 'Povijesni uvoz: vrijeme je tehnička oznaka.\nUser session note',
        exercises: [
          WorkoutExercise(
            exerciseId: 'bench-press',
            exerciseName: 'Bench press',
            notes: 'Bench user note\nIzvor: synthetic bench',
            sets: [
              for (final (index, reps) in <num?>[8, 8, 7.5, 0, null, 5].indexed)
                WorkoutSet(id: 's$index', weightKg: 70, repetitions: reps),
            ],
          ),
          WorkoutExercise(
            exerciseId: 't-bar-row',
            exerciseName: 'T-bar veslanje',
            notes: 'Synthetic user note',
            sets: const [
              WorkoutSet(id: 'm1', weightKg: 45, repetitions: 8),
              WorkoutSet(id: 'm2', weightKg: 50, repetitions: 9.5),
            ],
          ),
          WorkoutExercise(
            exerciseId: 'air-bike',
            exerciseName: 'Air bike',
            sets: [
              for (var index = 0; index < 8; index++)
                WorkoutSet(
                  id: 'c$index',
                  durationSeconds: 30,
                  restSeconds: 20,
                  cadenceRpm: 90.5,
                  notes: index == 0
                      ? 'Izvor: synthetic interval\nInterval user note'
                      : null,
                ),
            ],
          ),
        ],
      );
      final store = MemoryWorkoutStore()..seed(session);
      await openApp(tester, const Size(390, 844), store: store);
      await tapVisible(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Povijest'),
        ),
      );
      final dateText = MaterialLocalizations.of(
        tester.element(find.byType(ExpansionTile)),
      ).formatFullDate(date.toLocal());
      expect(find.text(dateText), findsOneWidget);
      expect(find.textContaining(RegExp(r'\b\d{1,2}:\d{2}\b')), findsNothing);
      await tapVisible(tester, find.text(dateText));
      expect(find.textContaining('Povijesni uvoz:'), findsNothing);
      expect(find.textContaining('Izvor:'), findsNothing);
      expect(find.text('Synthetic user note'), findsOneWidget);
      expect(find.text('User session note'), findsOneWidget);
      expect(find.text('Bench user note'), findsOneWidget);
      expect(find.textContaining('Interval user note'), findsOneWidget);
      final first = historyCell('Serija 1 · Težina: 70 kg');
      expect(first, findsOneWidget);
      expect(historyCell('Zajednička težina: 70 kg'), findsOneWidget);
      expect(
        tester.getRect(find.text('Bench press')).bottom,
        lessThanOrEqualTo(tester.getRect(first).top),
      );
      expect(
        historyCell('Serija 3 · Težina: 70 kg · Ponavljanja: 7,5'),
        findsOneWidget,
      );
      expect(
        historyCell('Serija 4 · Težina: 70 kg · Ponavljanja: 0'),
        findsOneWidget,
      );
      expect(
        historyCell('Serija 5 · Težina: 70 kg · Ponavljanja: —'),
        findsOneWidget,
      );
      expect(
        historyCell('Serija 6 · Težina: 70 kg · Ponavljanja: 5'),
        findsOneWidget,
      );
      expect(
        historyCell('Serija 1 · Težina: 45 kg · Ponavljanja: 8'),
        findsOneWidget,
      );
      expect(
        historyCell('Serija 2 · Težina: 50 kg · Ponavljanja: 9,5'),
        findsOneWidget,
      );
      expect(
        historyCell(
          'Serija 8 · Trajanje: 30 s · Odmor: 20 s · Kadenca: 90,5 o/min',
        ),
        findsOneWidget,
      );
      expect(find.text('Izbriši trening'), findsOneWidget);
      await tapVisible(tester, find.text('Bilješke i izvorni zapis'));
      expect(find.textContaining('Povijesni uvoz:'), findsOneWidget);
      expect(find.textContaining('Izvor: synthetic bench'), findsOneWidget);
      expect(find.textContaining('Izvor: synthetic interval'), findsOneWidget);
      expect(
        find.textContaining('Izvor: synthetic interval\nInterval user note'),
        findsOneWidget,
      );
      expect(
        (await LocalWorkoutRepository(
          store: store,
        ).loadHistory()).single.toMap(),
        session.toMap(),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Croatian destinations navigate to empty screens and back', (
    tester,
  ) async {
    await openApp(tester, const Size(390, 844));
    expect(find.text('Danas'), findsOneWidget);
    expect(
      Localizations.localeOf(tester.element(find.byType(Scaffold)))
          .languageCode,
      'hr',
    );
    expect(
      Theme.of(tester.element(find.byType(Scaffold))).brightness,
      Brightness.dark,
    );
    const screens = {
      'Trening': 'Tvoj prostor za trening',
      'Napredak': 'Još nema podataka',
      'Povijest': 'Još nema treninga',
      'Profil': 'Osobni profil',
      'Početna': 'Danas',
    };
    for (final entry in screens.entries) {
      final label = find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(entry.key),
      );
      await tester.tap(label);
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'Android system Back unwinds visited destinations and exits only at root',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await openApp(tester, const Size(390, 844));
      Destination current() =>
          tester.widget<GymShell>(find.byType(GymShell)).current;
      Future<void> select(Destination destination) => tapVisible(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(destination.label),
        ),
      );
      expect(current(), Destination.home);
      await tapVisible(tester, find.text('Otvori trening'));
      expect(current(), Destination.workout);
      await select(Destination.history);
      await select(Destination.history);
      await select(Destination.profile);
      expect(current(), Destination.profile);
      for (final destination in [
        Destination.history,
        Destination.workout,
        Destination.home,
      ]) {
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expect(current(), destination);
      }
      expect(await tester.binding.handlePopRoute(), isFalse);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
    skip: kIsWeb,
  );

  testWidgets(
    'Android Back dismisses picker first and preserves active workout draft',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final store = MemoryWorkoutStore();
      await openApp(tester, const Size(390, 844), store: store);
      await tapVisible(tester, find.text('Otvori trening'));
      await tapVisible(tester, find.text('Započni trening'));
      final repository = LocalWorkoutRepository(store: store);
      final draftId = (await repository.loadDraft()).draft!.session.id;
      await tapVisible(tester, find.text('Dodaj vježbe'));
      expect(input('Pretraži vježbe'), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(input('Pretraži vježbe'), findsNothing);
      expect(
        tester.widget<GymShell>(find.byType(GymShell)).current,
        Destination.workout,
      );
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(
        tester.widget<GymShell>(find.byType(GymShell)).current,
        Destination.home,
      );
      expect((await repository.loadDraft()).draft!.session.id, draftId);
      expect(await repository.loadHistory(), isEmpty);
      await tapVisible(tester, find.text('Otvori trening'));
      expect(find.text('Dodaj vježbe'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    skip: kIsWeb,
  );

  testWidgets(
    'Completed workout deletion needs confirmation and updates history and reference',
    (tester) async {
      final date = DateTime.utc(2025, 1, 2, 12);
      final store = MemoryWorkoutStore()
        ..seed(
          WorkoutSession(
            id: 'delete-me',
            startedAt: date,
            completedAt: date,
            exercises: [
              WorkoutExercise(
                exerciseId: 'bench-press',
                exerciseName: 'Bench press',
                sets: const [
                  WorkoutSet(id: 'set-1', weightKg: 50, repetitions: 5.5),
                ],
              ),
            ],
          ),
        );
      await openApp(tester, const Size(390, 844), store: store);
      await tapVisible(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Povijest'),
        ),
      );
      await tapVisible(tester, find.byType(ExpansionTile));
      await tapVisible(tester, find.text('Izbriši trening'));
      expect(find.text('Izbrisati trening?'), findsOneWidget);
      await tapVisible(tester, find.text('Odustani'));
      expect(
        (await LocalWorkoutRepository(store: store).loadHistory()).length,
        1,
      );
      await tapVisible(tester, find.text('Izbriši trening'));
      await tapVisible(
        tester,
        find.widgetWithText(FilledButton, 'Izbriši trening'),
      );
      expect(find.text('Još nema treninga'), findsOneWidget);
      expect((await store.readRecords())['delete-me']!.payload, isNull);
      await tapVisible(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Napredak'),
        ),
      );
      expect(find.text('Još nema podataka'), findsOneWidget);
      await tapVisible(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Trening'),
        ),
      );
      await tapVisible(tester, find.text('Započni trening'));
      await tapVisible(tester, find.text('Dodaj vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'Bench press');
      await tester.pumpAndSettle();
      await tapVisible(
        tester,
        find.widgetWithText(CheckboxListTile, 'Bench press'),
      );
      await tapVisible(tester, find.text('Potvrdi odabir (1)'));
      expect(find.textContaining('Prošli trening'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Theme switches from the profile without resetting the route', (
    tester,
  ) async {
    await openApp(tester, const Size(390, 844));
    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tamna tema'));
    await tester.pumpAndSettle();
    expect(find.text('Osobni profil'), findsOneWidget);
    expect(
      Theme.of(tester.element(find.byType(Scaffold))).brightness,
      Brightness.light,
    );
    await tester.tap(find.byTooltip('Uključi tamnu temu'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(Scaffold))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('Workout picker hides archived diagnostics and finds new alias', (
    tester,
  ) async {
    await openApp(tester, const Size(390, 844));
    await tapVisible(tester, find.text('Otvori trening'));
    await tapVisible(tester, find.text('Započni trening'));
    await tapVisible(tester, find.text('Dodaj vježbe'));
    await tester.enterText(input('Pretraži vježbe'), 'Dijagnostika');
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.text('Nema vježbi za ovaj odabir.'), findsOneWidget);
    await tester.enterText(input('Pretraži vježbe'), 'incline chest press');
    await tester.pumpAndSettle();
    await tapVisible(
      tester,
      find.byKey(const ValueKey('kosi-potisak-na-spravi')),
    );
    await tapVisible(tester, find.text('Potvrdi odabir (1)'));
    expect(find.text('Kosi potisak na spravi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Adding an exercise retains archived draft exercises and inputs',
    (tester) async {
      final store = MemoryWorkoutStore();
      final repository = LocalWorkoutRepository(store: store);
      final started = await repository.start(await repository.loadDraft());
      final original = WorkoutDraft(
        WorkoutSession(
          id: started.draft!.session.id,
          startedAt: started.draft!.session.startedAt,
          exercises: [
            WorkoutExercise(
              exerciseId: 'dijagnostika',
              exerciseName: 'Dijagnostika',
              sets: const [WorkoutSet(id: 'legacy-body', weightKg: 80.5)],
            ),
            WorkoutExercise(
              exerciseId: 'kf1-test',
              exerciseName: 'KF1 test',
              sets: const [WorkoutSet(id: 'legacy-fitness', speedKmh: 12.5)],
            ),
          ],
        ),
        inputs: const {
          'legacy-body': {'weightKg': '80,5'},
          'legacy-fitness': {'speedKmh': '12,5'},
        },
      );
      await repository.save(started, original);
      await openApp(tester, const Size(390, 844), store: store);
      await tapVisible(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Trening'),
        ),
      );
      await tapVisible(tester, find.text('Uredi odabir vježbi'));
      await tester.enterText(input('Pretraži vježbe'), 'Dijagnostika');
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsNothing);
      await tester.enterText(input('Pretraži vježbe'), 'KF1 test');
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsNothing);
      await tester.enterText(input('Pretraži vježbe'), 'Bench press');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const ValueKey('bench-press')));
      await tapVisible(tester, find.text('Potvrdi odabir (3)'));
      final saved = (await repository.loadDraft()).draft!;
      expect(
        saved.session.exercises.take(2).map((e) => e.toMap()).toList(),
        original.session.exercises.map((e) => e.toMap()).toList(),
      );
      expect(saved.session.exercises.last.exerciseId, 'bench-press');
      expect(saved.inputs, original.inputs);
      await tester.pumpWidget(const SizedBox.shrink());
      await openApp(tester, const Size(390, 844), store: store);
      await tapVisible(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Trening'),
        ),
      );
      expect(find.text('Dijagnostika'), findsWidgets);
      expect(find.text('KF1 test'), findsWidgets);
      expect(find.text('Bench press'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [const Size(320, 568), const Size(1440, 900)]) {
    testWidgets('Home action opens workout at $size', (tester) async {
      await openApp(tester, size);
      await tester.tap(find.text('Otvori trening'));
      await tester.pumpAndSettle();
      expect(find.text('Tvoj prostor za trening'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(320, 568), const Size(1440, 900)]) {
    testWidgets('Picks and edits workout exercises at $size', (tester) async {
      await openApp(tester, size);
      await tester.tap(find.text('Otvori trening'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Započni trening'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dodaj vježbe'));
      await tester.pumpAndSettle();

      await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
      await tester.pumpAndSettle();
      expect(find.text('Bench press'), findsNothing);
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Čučanj'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Očisti pretragu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sve skupine'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Noge').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sve vrste'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kardio').last);
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsOneWidget);
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Trčanje'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Potvrdi odabir (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Čučanj'), findsOneWidget);
      expect(find.text('Trčanje'), findsOneWidget);

      await tester.tap(find.text('Uredi odabir vježbi'));
      await tester.pumpAndSettle();
      await tester.enterText(input('Pretraži vježbe'), 'TRCANJE');
      await tester.pumpAndSettle();
      final running = find.widgetWithText(CheckboxListTile, 'Trčanje');
      expect(tester.widget<CheckboxListTile>(running).value, isTrue);
      await tester.tap(running);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Zatvori odabir'));
      await tester.pumpAndSettle();
      expect(find.text('Trčanje'), findsOneWidget);

      await tester.tap(find.text('Uredi odabir vježbi'));
      await tester.pumpAndSettle();
      await tester.enterText(input('Pretraži vježbe'), 'TRCANJE');
      await tester.pumpAndSettle();
      await tester.tap(running);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Potvrdi odabir (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Trčanje'), findsNothing);
      expect(find.text('Čučanj'), findsOneWidget);

      await tester.tap(find.text('Profil'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trening'));
      await tester.pumpAndSettle();
      expect(find.text('Čučanj'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Edits stable sets, confirms removal and opens completed history',
    (tester) async {
      await openApp(tester, const Size(390, 844));
      await tapVisible(tester, find.text('Trening'));
      await tapVisible(tester, find.text('Započni trening'));
      await tapVisible(tester, find.text('Dodaj vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Čučanj'));
      await tapVisible(tester, find.text('Potvrdi odabir (1)'));

      await tapVisible(tester, find.text('Završi trening'));
      expect(
        find.text('Unesi ponavljanja za barem jednu seriju.'),
        findsOneWidget,
      );
      await tapVisible(tester, find.byTooltip('Prikaži serije · Čučanj'));
      await tapVisible(tester, find.text('Dodaj seriju'));
      await tapVisible(tester, find.text('Dodaj seriju'));
      final weights = input('Težina (kg)');
      final repetitions = input('Ponavljanja');
      await tester.ensureVisible(weights.first);
      await tester.enterText(weights.first, '15,');
      await tester.pumpAndSettle();
      await tester.ensureVisible(repetitions.last);
      await tester.enterText(repetitions.last, '0');
      await tester.pumpAndSettle();
      final survivingRow = tester
          .widget<TextField>(repetitions.last)
          .controller;
      await tapVisible(tester, find.byTooltip('Ukloni seriju 1 · Čučanj'));
      expect(
        tester.widget<TextField>(repetitions).controller,
        same(survivingRow),
      );
      expect(survivingRow!.text, '0');

      await tapVisible(tester, find.text('Uredi odabir vježbi'));
      await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Čučanj'));
      await tapVisible(tester, find.text('Potvrdi odabir (0)'));
      await tapVisible(tester, find.text('Odustani'));
      expect(tester.widget<TextField>(repetitions).controller!.text, '0');

      await tapVisible(tester, find.text('Završi trening'));
      expect(find.text('Trening je spremljen.'), findsOneWidget);
      await tapVisible(tester, find.text('Povijest'));
      await tapVisible(tester, find.byType(ExpansionTile));
      expect(find.text('Čučanj'), findsOneWidget);
      expect(historyCell('Serija 1 · Ponavljanja: 0'), findsOneWidget);

      await tapVisible(tester, find.text('Trening'));
      await tapVisible(tester, find.text('Započni trening'));
      await tapVisible(tester, find.text('Dodaj vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Čučanj'));
      await tapVisible(tester, find.text('Potvrdi odabir (1)'));
      expect(tester.widget<TextField>(input('1')).controller!.text, '0');
      await tapVisible(tester, find.byTooltip('Prikaži serije · Čučanj'));
      await tapVisible(tester, find.byTooltip('Ukloni vježbu Čučanj'));
      await tapVisible(tester, find.text('Ukloni'));
      expect(repetitions, findsNothing);
      await tapVisible(tester, find.text('Dodaj vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Čučanj'));
      await tapVisible(tester, find.text('Potvrdi odabir (1)'));
      expect(tester.widget<TextField>(input('1')).controller!.text, '0');
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [const Size(360, 760), const Size(1440, 900)]) {
    testWidgets(
      'Compact workout aligns fields at $size and restores slot gaps',
      (tester) async {
        final store = MemoryWorkoutStore();
        await openApp(tester, size, store: store);
        await tapVisible(tester, find.text('Otvori trening'));
        await tapVisible(tester, find.text('Započni trening'));
        await tapVisible(tester, find.text('Dodaj vježbe'));
        await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
        await tester.pumpAndSettle();
        await tapVisible(
          tester,
          find.widgetWithText(CheckboxListTile, 'Čučanj'),
        );
        await tapVisible(tester, find.text('Potvrdi odabir (1)'));

        final name = tester.getRect(find.text('Čučanj'));
        final firstField = tester.getRect(input('kg'));
        expect(name.bottom, lessThanOrEqualTo(firstField.top));
        expect(name.height, lessThan(30));
        for (final label in ['kg', '1', '2', '3', '4']) {
          expect(
            tester.getCenter(input(label)).dy,
            closeTo(firstField.center.dy, 1),
          );
        }
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Semantics &&
                widget.properties.label == 'Ponavljanja serije 4 · Čučanj',
          ),
          findsOneWidget,
        );
        await tester.enterText(input('kg'), '12,');
        await tester.enterText(input('2'), '8');
        await tester.enterText(input('4'), '0');
        await tester.pumpAndSettle();
        await tester.enterText(input('2'), '');
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        await openApp(tester, size, store: store);
        await tapVisible(tester, find.text('Trening'));
        expect(tester.widget<TextField>(input('kg')).controller!.text, '12,');
        expect(tester.widget<TextField>(input('2')).controller!.text, isEmpty);
        expect(tester.widget<TextField>(input('4')).controller!.text, '0');
        await tapVisible(tester, find.byTooltip('Uključi svijetlu temu'));
        expect(tester.widget<TextField>(input('4')).controller!.text, '0');
        await tester.enterText(input('kg'), '12,5');
        await tester.pumpAndSettle();
        await tapVisible(tester, find.text('Završi trening'));
        await tapVisible(tester, find.text('Povijest'));
        await tapVisible(tester, find.byType(ExpansionTile));
        expect(
          historyCell('Serija 1 · Težina: 12,5 kg · Ponavljanja: 0'),
          findsOneWidget,
        );
        expect(historyCell('Serija 2 ·'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Both editors accept fractional reps; history and prefill preserve them',
    (tester) async {
      final store = MemoryWorkoutStore();
      final repository = LocalWorkoutRepository(store: store);
      await openApp(tester, const Size(390, 844), store: store);
      await tapVisible(tester, find.text('Trening'));
      await tapVisible(tester, find.text('Započni trening'));
      await tapVisible(tester, find.text('Dodaj vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Čučanj'));
      await tapVisible(tester, find.text('Potvrdi odabir (1)'));
      expect(
        tester.widget<TextField>(input('1')).keyboardType,
        const TextInputType.numberWithOptions(decimal: true),
      );
      await tester.enterText(input('kg'), '20');
      await tester.enterText(input('1'), '4,5');
      await tester.enterText(input('2'), '7.5');
      await tester.enterText(input('3'), '4,');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Završi trening'));
      expect(await repository.loadHistory(), isEmpty);
      await tester.enterText(input('3'), '4.0');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byTooltip('Prikaži serije · Čučanj'));
      final reps = input('Ponavljanja');
      expect(
        tester.widget<TextField>(reps.first).keyboardType,
        const TextInputType.numberWithOptions(decimal: true),
      );
      await tester.enterText(reps.at(1), '7,25');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Završi trening'));
      final result =
          (await repository.loadHistory()).single.exercises.single.sets;
      expect(result.map((set) => set.repetitions), [4.5, 7.25, 4]);
      await tapVisible(tester, find.text('Povijest'));
      await tapVisible(tester, find.byType(ExpansionTile));
      expect(
        historyCell('Serija 1 · Težina: 20 kg · Ponavljanja: 4,5'),
        findsOneWidget,
      );
      expect(
        historyCell('Serija 2 · Težina: 20 kg · Ponavljanja: 7,25'),
        findsOneWidget,
      );
      expect(
        historyCell('Serija 3 · Težina: 20 kg · Ponavljanja: 4'),
        findsOneWidget,
      );
      await tapVisible(tester, find.text('Trening'));
      await tapVisible(tester, find.text('Započni trening'));
      await tapVisible(tester, find.text('Dodaj vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Čučanj'));
      await tapVisible(tester, find.text('Potvrdi odabir (1)'));
      expect(tester.widget<TextField>(input('1')).controller!.text, '4,5');
      expect(tester.widget<TextField>(input('2')).controller!.text, '7,25');
      expect(tester.widget<TextField>(input('3')).controller!.text, '4');
      expect(tester.takeException(), isNull);
    },
  );

  for (final (rawWeight, displayedWeight, savedWeight) in [
    ('70,5', '70,5', 70.5),
    ('70.5', '70.5', 70.5),
    ('70,', '70,5', 70.5),
    ('0', '0', 0.0),
    ('neispravno', '70,5', 70.5),
  ]) {
    testWidgets('First detailed set preserves shared weight "$rawWeight"', (
      tester,
    ) async {
      final store = MemoryWorkoutStore();
      final repository = LocalWorkoutRepository(store: store);
      await openApp(tester, const Size(390, 844), store: store);
      await tapVisible(tester, find.text('Trening'));
      await tapVisible(tester, find.text('Započni trening'));
      await tapVisible(tester, find.text('Dodaj vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Čučanj'));
      await tapVisible(tester, find.text('Potvrdi odabir (1)'));
      await tester.enterText(input('kg'), rawWeight);
      await tester.pumpAndSettle();

      await tapVisible(tester, find.byTooltip('Prikaži serije · Čučanj'));
      await tapVisible(tester, find.text('Dodaj seriju'));
      expect(
        tester.widget<TextField>(input('Težina (kg)')).controller!.text,
        rawWeight,
      );
      await tester.enterText(input('Ponavljanja'), '8');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byTooltip('Sakrij serije · Čučanj'));
      expect(tester.widget<TextField>(input('kg')).controller!.text, rawWeight);

      if (rawWeight != displayedWeight) {
        await tapVisible(tester, find.text('Završi trening'));
        expect(await repository.loadHistory(), isEmpty);
        expect(
          tester.widget<TextField>(input('kg')).controller!.text,
          rawWeight,
        );
        await tester.enterText(input('kg'), displayedWeight);
        await tester.pumpAndSettle();
      }
      await tapVisible(tester, find.text('Završi trening'));
      final set =
          (await repository.loadHistory()).single.exercises.single.sets.single;
      expect(set.weightKg, savedWeight);
      expect(set.repetitions, 8);
    });
  }

  testWidgets(
    'Detailed editor retains mixed weights, extra sets and duration',
    (tester) async {
      final store = MemoryWorkoutStore()
        ..seed(
          WorkoutSession(
            id: 'synthetic-prior',
            startedAt: DateTime.utc(2025, 1, 1, 12),
            completedAt: DateTime.utc(2025, 1, 1, 13),
            exercises: [
              WorkoutExercise(
                exerciseId: 'cucanj',
                exerciseName: 'Čučanj',
                sets: [
                  for (var index = 0; index < 5; index++)
                    WorkoutSet(
                      id: 'prior-$index',
                      weightKg: 10.0 + index,
                      repetitions: index,
                    ),
                  const WorkoutSet(id: 'prior-duration', durationSeconds: 30),
                ],
              ),
            ],
          ),
        );
      await openApp(tester, const Size(390, 844), store: store);
      await tapVisible(tester, find.text('Trening'));
      await tapVisible(tester, find.text('Započni trening'));
      await tapVisible(tester, find.text('Dodaj vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Čučanj'));
      await tapVisible(tester, find.text('Potvrdi odabir (1)'));
      expect(find.text('0/6'), findsOneWidget);
      expect(input('kg'), findsNothing);
      await tapVisible(tester, find.byTooltip('Prikaži serije · Čučanj'));

      final weights = input('Težina (kg)');
      expect(weights, findsNWidgets(6));
      expect(find.text('Trajanje: 30 s'), findsOneWidget);
      await tester.ensureVisible(weights.at(4));
      await tester.enterText(weights.at(4), '18.5');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Završi trening'));
      final session = (await LocalWorkoutRepository(
        store: store,
      ).loadHistory()).first;
      final sets = session.exercises.single.sets;
      expect(sets.map((set) => set.weightKg), [10, 11, 12, 13, 18.5, null]);
      expect(sets.last.durationSeconds, 30);
      expect(tester.takeException(), isNull);
    },
  );

  Future<void> startExercise(WidgetTester tester, String name) async {
    await tapVisible(tester, find.text('Trening'));
    await tapVisible(tester, find.text('Započni trening'));
    await tapVisible(tester, find.text('Dodaj vježbe'));
    await tester.enterText(input('Pretraži vježbe'), name);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.widgetWithText(CheckboxListTile, name));
    await tapVisible(tester, find.text('Potvrdi odabir (1)'));
  }

  Future<void> enter(WidgetTester tester, Finder finder, String value) async {
    await tester.ensureVisible(finder);
    await tester.enterText(finder, value);
    await tester.pumpAndSettle();
  }

  testWidgets('Previous exercise reference stays visible and read-only', (
    tester,
  ) async {
    final store = MemoryWorkoutStore();
    void seed(String id, int day, String exerciseId, List<WorkoutSet> sets) {
      store.seed(
        WorkoutSession(
          id: id,
          startedAt: DateTime.utc(2025, 1, day, 12),
          completedAt: DateTime.utc(2025, 1, day, 13),
          exercises: [
            WorkoutExercise(
              exerciseId: exerciseId,
              exerciseName: 'Synthetic exercise',
              sets: sets,
            ),
          ],
        ),
      );
    }

    seed('older', 1, 'bench-press', const [
      WorkoutSet(id: 'old', weightKg: 20, repetitions: 2),
    ]);
    seed('previous', 2, 'bench-press', const [
      WorkoutSet(id: 'first', weightKg: 60, repetitions: 5.5),
      WorkoutSet(id: 'second', weightKg: 60, repetitions: 8),
      WorkoutSet(id: 'third', weightKg: 60, repetitions: 6),
    ]);
    seed('unrelated', 3, 'air-bike', const [
      WorkoutSet(id: 'cardio', durationSeconds: 30),
    ]);
    store.completionState = WorkoutSyncState.conflict;
    seed('conflict', 4, 'bench-press', const [
      WorkoutSet(id: 'not-trusted', weightKg: 99, repetitions: 1),
    ]);
    store.completionState = WorkoutSyncState.local;
    await openApp(tester, const Size(320, 844), store: store);
    await startExercise(tester, 'Bench press');
    expect(find.textContaining('Prošli trening'), findsOneWidget);
    expect(
      tester.getRect(find.textContaining('Prošli trening')).top,
      greaterThanOrEqualTo(tester.getRect(input('4')).bottom),
    );
    expect(find.text('1. 60 kg × 5,5 pon.'), findsOneWidget);
    expect(find.text('2. 60 kg × 8 pon.'), findsOneWidget);
    expect(find.text('3. 60 kg × 6 pon.'), findsOneWidget);
    expect(find.textContaining('99 kg'), findsNothing);
    expect(find.textContaining('20 kg ×'), findsNothing);
    await enter(tester, input('kg'), '65');
    await enter(tester, input('1'), '7');
    expect(find.text('1. 60 kg × 5,5 pon.'), findsOneWidget);
    expect(find.textContaining('65 kg ×'), findsNothing);
    await tapVisible(tester, find.byTooltip('Prikaži serije · Bench press'));
    expect(find.text('1. 60 kg × 5,5 pon.'), findsOneWidget);
    expect(
      tester.getRect(find.textContaining('Prošli trening')).top,
      greaterThanOrEqualTo(tester.getRect(find.text('Dodaj seriju')).bottom),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Legacy four-set plank offers duration slots and keeps prior values',
    (tester) async {
      final store = MemoryWorkoutStore()
        ..seed(
          WorkoutSession(
            id: 'legacy-plank',
            startedAt: DateTime.utc(2025, 1, 1, 12),
            completedAt: DateTime.utc(2025, 1, 1, 13),
            exercises: [
              WorkoutExercise(
                exerciseId: 'bocni-plank',
                exerciseName: 'Bočni plank',
                sets: [
                  for (var i = 0; i < 4; i++)
                    WorkoutSet(
                      id: 'legacy-$i',
                      repetitions: 4 + i,
                      weightKg: i == 2 ? 5 : null,
                    ),
                ],
              ),
            ],
          ),
        );
      final repository = LocalWorkoutRepository(store: store);
      await openApp(tester, const Size(360, 760), store: store);
      await startExercise(tester, 'Bočni plank');
      expect(find.text('Serije: 4'), findsNothing);
      expect(find.text('Trajanje (s)'), findsOneWidget);
      for (var i = 1; i <= 4; i++) {
        expect(input('$i'), findsOneWidget);
        expect(tester.widget<TextField>(input('$i')).controller!.text, isEmpty);
      }
      expect(input('1 s'), findsNothing);
      await enter(tester, input('1'), '1:15');
      await enter(tester, input('3'), '45');
      await enter(tester, input('3'), '');
      await enter(tester, input('4'), '60');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await openApp(tester, const Size(360, 760), store: store);
      await tapVisible(tester, find.text('Trening'));
      expect(tester.widget<TextField>(input('1')).controller!.text, '1:15');
      expect(tester.widget<TextField>(input('3')).controller!.text, isEmpty);
      final draft = (await repository.loadDraft()).draft!;
      final sets = draft.session.exercises.single.sets;
      expect(sets.map((set) => set.repetitions), [4, 5, 6, 7]);
      expect(sets.map((set) => set.durationSeconds), [75, null, null, 60]);
      expect(sets[2].weightKg, 5);
      final prior =
          (await repository.loadHistory()).single.exercises.single.sets;
      expect(prior.every((set) => set.durationSeconds == null), isTrue);
      await tapVisible(tester, find.byTooltip('Prikaži serije · Bočni plank'));
      expect(input('Trajanje (s ili min:sek)'), findsNWidgets(4));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Retained cardio metadata survives compact slot additions', (
    tester,
  ) async {
    final store = MemoryWorkoutStore()
      ..seed(
        WorkoutSession(
          id: 'legacy-interval',
          startedAt: DateTime.utc(2025, 1, 1, 12),
          completedAt: DateTime.utc(2025, 1, 1, 13),
          exercises: [
            WorkoutExercise(
              exerciseId: 'air-bike',
              exerciseName: 'Air bike',
              sets: const [
                WorkoutSet(id: 'interval', durationSeconds: 30, cadenceRpm: 90),
              ],
            ),
          ],
        ),
      );
    await openApp(tester, const Size(390, 844), store: store);
    await startExercise(tester, 'Air bike');
    expect(input('kg'), findsNothing);
    expect(tester.widget<TextField>(input('1')).controller!.text, '30');
    await enter(tester, input('4'), '20');
    await enter(tester, input('4'), '');
    await enter(tester, input('3'), '0:45');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await openApp(tester, const Size(390, 844), store: store);
    await tapVisible(tester, find.text('Trening'));
    expect(tester.widget<TextField>(input('2')).controller!.text, isEmpty);
    expect(tester.widget<TextField>(input('3')).controller!.text, '0:45');
    expect(tester.widget<TextField>(input('4')).controller!.text, isEmpty);
    await tapVisible(tester, find.text('Završi trening'));
    final sets = (await LocalWorkoutRepository(
      store: store,
    ).loadHistory()).first.exercises.single.sets;
    expect(sets.length, 2);
    expect(sets.map((set) => set.durationSeconds), [30, 45]);
    expect(sets.first.cadenceRpm, 90);
    expect(sets.last.cadenceRpm, isNull);
    expect(tester.takeException(), isNull);
  });

  for (final name in [
    'Iskoraci',
    'Bench press',
    'Bugarski čučanj',
    'Air bike',
  ]) {
    testWidgets('Consistent exercise header and field row for $name', (
      tester,
    ) async {
      await openApp(tester, const Size(390, 844));
      await startExercise(tester, name);
      final title = tester.getRect(find.text(name));
      final first = tester.getRect(input('1'));
      expect(title.bottom, lessThanOrEqualTo(first.top));
      if (name == 'Air bike') {
        expect(input('kg'), findsNothing);
        expect(find.text('Trajanje (s)'), findsOneWidget);
      } else {
        expect(
          tester.getRect(input('kg')).center.dy,
          closeTo(first.center.dy, 1),
        );
      }
      for (final label in ['1', '2', '3', '4']) {
        expect(
          tester.getRect(input(label)).center.dy,
          closeTo(first.center.dy, 1),
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Cardio uses four second slots, eight intervals and prefill', (
    tester,
  ) async {
    final store = MemoryWorkoutStore();
    await openApp(tester, const Size(390, 844), store: store);
    await startExercise(tester, 'Air bike');
    expect(input('kg'), findsNothing);
    for (var i = 1; i <= 4; i++) {
      await enter(tester, input('$i'), i == 1 ? '1:15' : '20');
    }
    await tapVisible(tester, find.byTooltip('Prikaži serije · Air bike'));
    expect(input('Težina (kg)'), findsNothing);
    expect(input('Trajanje (s ili min:sek)'), findsNWidgets(4));
    await enter(tester, input('Odmor (s ili min:sek)').first, '0:30');
    await enter(tester, input('Kadenca (RPM)').first, '91,5');
    for (var i = 4; i < 8; i++) {
      await tapVisible(tester, find.text('Dodaj seriju'));
      await enter(tester, input('Trajanje (s ili min:sek)').at(i), '15');
    }
    await tapVisible(tester, find.text('Završi trening'));
    final history = await LocalWorkoutRepository(store: store).loadHistory();
    final sets = history.single.exercises.single.sets;
    expect(sets.length, 8);
    expect(sets.map((set) => set.durationSeconds), [
      75,
      20,
      20,
      20,
      15,
      15,
      15,
      15,
    ]);
    expect(sets.first.restSeconds, 30);
    expect(sets.first.cadenceRpm, 91.5);
    expect(sets.every((set) => set.weightKg == null), isTrue);
    expect(sets[1].restSeconds, isNull);
    await tapVisible(tester, find.text('Započni trening'));
    await tapVisible(tester, find.text('Dodaj vježbe'));
    await tester.enterText(input('Pretraži vježbe'), 'Air bike');
    await tester.pumpAndSettle();
    await tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Air bike'));
    await tapVisible(tester, find.text('Potvrdi odabir (1)'));
    expect(find.text('0/8'), findsOneWidget);
    expect(
      find.text('1. Trajanje: 75 s · Odmor: 30 s · Kadenca: 91,5 o/min'),
      findsOneWidget,
    );
    expect(find.text('8. Trajanje: 15 s'), findsOneWidget);
    await tapVisible(tester, find.byTooltip('Prikaži serije · Air bike'));
    expect(input('Trajanje (s ili min:sek)'), findsNWidgets(8));
    final eighthCheck = find.byKey(
      const ValueKey(('completion', 'Označi seriju 8 · Air bike')),
    );
    await tapVisible(tester, eighthCheck);
    expect(tester.widget<Checkbox>(eighthCheck).value, isTrue);
    final exerciseCheck = find.byKey(
      const ValueKey(('completion', 'Označi cijelu vježbu · Air bike')),
    );
    await tapVisible(tester, exerciseCheck);
    expect(tester.widget<Checkbox>(exerciseCheck).value, isTrue);
    expect(find.text('8/8'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(input('Trajanje (s ili min:sek)').first)
          .controller!
          .text,
      '75',
    );
    expect(tester.takeException(), isNull);
  });

  for (final (name, id) in [
    ('Propadanja', 'propadanja'),
    ('Zgibovi', 'zgibovi'),
    ('Zgibovi – neutralni hvat', 'zgibovi-neutralni-hvat'),
  ]) {
    testWidgets(
      '$name retains repetitions and mixed resistance when collapsed',
      (tester) async {
        final store = MemoryWorkoutStore();
        await openApp(tester, const Size(360, 760), store: store);
        await startExercise(tester, name);
        await enter(tester, input('1'), '8,5');
        await enter(tester, input('3'), '7');
        await tapVisible(tester, find.text('Vrsta otpora'));
        final modes = find.byWidgetPredicate(
          (w) =>
              w is DropdownButtonFormField<String> &&
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.endsWith('-resistanceMode'),
        );
        await tapVisible(tester, modes.first);
        await tapVisible(tester, find.text('Traka').last);
        await enter(tester, input('Elastična traka').first, 'Synthetic green');
        await tapVisible(tester, modes.last);
        await tapVisible(tester, find.text('Dodatna težina').last);
        await enter(tester, input('Dodatna težina (kg)').last, '5,5');
        await tapVisible(tester, find.byTooltip('Sakrij serije · $name'));
        expect(tester.widget<TextField>(input('1')).controller!.text, '8,5');
        expect(tester.widget<TextField>(input('3')).controller!.text, '7');
        expect(find.text('1. Traka: Synthetic green'), findsOneWidget);
        expect(find.text('3. Dodatna težina · 5,5 kg'), findsOneWidget);
        await enter(tester, input('1'), '9,5');
        await enter(tester, input('4'), '6');
        // Blank repetition must not delete existing resistance metadata.
        await enter(tester, input('3'), '');
        await enter(tester, input('3'), '7,5');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await openApp(tester, const Size(360, 760), store: store);
        await tapVisible(tester, find.text('Trening'));
        final repo = LocalWorkoutRepository(store: store);
        final sets =
            (await repo.loadDraft()).draft!.session.exercises.single.sets;
        expect(sets.map((set) => set.repetitions), [9.5, 7.5, 6]);
        expect(sets.first.resistanceMode, ResistanceMode.band);
        expect(sets.first.resistanceBand, 'Synthetic green');
        expect(sets[1].resistanceMode, ResistanceMode.externalWeight);
        expect(sets[1].weightKg, 5.5);
        expect(sets.last.resistanceMode, isNull);
        expect(sets.last.weightKg, isNull);
        expect(tester.widget<TextField>(input('3')).controller!.text, '7,5');
        await tapVisible(tester, find.text('Završi trening'));
        final completed = (await repo.loadHistory()).single.exercises.single;
        expect(completed.exerciseId, id);
        expect(
          completed.sets.map((set) => set.toMap()),
          sets.map((set) => set.toMap()),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Long bodyweight sets stay readable without expanding', (
    tester,
  ) async {
    final store = MemoryWorkoutStore()
      ..seed(
        WorkoutSession(
          id: 'synthetic-long-pullups',
          startedAt: DateTime.utc(2025, 1, 1),
          completedAt: DateTime.utc(2025, 1, 1, 1),
          exercises: [
            WorkoutExercise(
              exerciseId: 'zgibovi',
              exerciseName: 'Zgibovi',
              sets: [
                for (var i = 0; i < 6; i++)
                  WorkoutSet(
                    id: 'pull-$i',
                    repetitions: i + 1,
                    resistanceMode: ResistanceMode.assisted,
                    assistanceKg: 20,
                  ),
              ],
            ),
          ],
        ),
      );
    await openApp(tester, const Size(360, 760), store: store);
    await startExercise(tester, 'Zgibovi');
    expect(
      find.text('6. 6 pon. · Potpomognuto · Pomoć: 20 kg'),
      findsNWidgets(2),
    );
    await tapVisible(tester, find.text('Vrsta otpora'));
    expect(input('Ponavljanja'), findsNWidgets(6));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Carry retains total kg and unknown or recorded equipment metadata',
    (tester) async {
      final store = MemoryWorkoutStore();
      await openApp(tester, const Size(390, 844), store: store);
      await startExercise(tester, "Farmer's carry");
      await enter(tester, input('kg'), '48');
      await enter(tester, input('1'), '0:40');
      await tapVisible(
        tester,
        find.byTooltip("Prikaži serije · Farmer's carry"),
      );
      expect(
        tester.widget<TextField>(input('Ukupna težina (kg)')).controller!.text,
        '48',
      );
      await enter(tester, input('Udaljenost (m)'), '25');
      final count = find.byWidgetPredicate(
        (w) =>
            w is DropdownButtonFormField<String> &&
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.endsWith(
              '-carryKettlebellCount',
            ),
      );
      await tapVisible(tester, count);
      await tapVisible(tester, find.text('Dvije').last);
      final position = find.byWidgetPredicate(
        (w) =>
            w is DropdownButtonFormField<String> &&
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.endsWith('-carryPosition'),
      );
      await tapVisible(tester, position);
      await tapVisible(tester, find.text('Uz tijelo').last);
      await tapVisible(tester, find.text('Završi trening'));
      final sets = (await LocalWorkoutRepository(
        store: store,
      ).loadHistory()).single.exercises.single.sets;
      expect(sets.single.weightKg, 48);
      expect(sets.single.durationSeconds, 40);
      expect(sets.single.distanceMeters, 25);
      expect(sets.single.carryKettlebellCount, 2);
      expect(sets.single.carryPosition, CarryPosition.sides);
      expect(sets.single.carryLaterality, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Isometric permits seconds and external load; archived breathing is hidden',
    (tester) async {
      final store = MemoryWorkoutStore();
      await openApp(tester, const Size(390, 844), store: store);
      await startExercise(tester, 'Wall sit');
      await enter(tester, input('kg'), '12,5');
      await enter(tester, input('1'), '45');
      await tapVisible(tester, find.text('Završi trening'));
      final sets = (await LocalWorkoutRepository(
        store: store,
      ).loadHistory()).single.exercises.single.sets;
      expect(sets.single.weightKg, 12.5);
      expect(sets.single.durationSeconds, 45);
      expect(sets.single.repetitions, isNull);
      await tapVisible(tester, find.text('Započni trening'));
      await tapVisible(tester, find.text('Dodaj vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'Disanje');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(CheckboxListTile, 'Disanje'), findsNothing);
      expect(find.text('Nema vježbi za ovaj odabir.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Existing breathing draft and history survive catalog archive', (
    tester,
  ) async {
    final store = MemoryWorkoutStore()
      ..seed(
        WorkoutSession(
          id: 'legacy-breathing',
          startedAt: DateTime.utc(2025, 1, 1, 12),
          completedAt: DateTime.utc(2025, 1, 1, 13),
          exercises: [
            WorkoutExercise(
              exerciseId: 'disanje',
              exerciseName: 'Disanje',
              sets: const [
                WorkoutSet(id: 'old', notes: 'Synthetic historical note'),
              ],
            ),
          ],
        ),
      );
    final repository = LocalWorkoutRepository(store: store);
    final started = await repository.start(await repository.loadDraft());
    await repository.save(
      started,
      started.draft!.withExercises([
        WorkoutExercise(
          exerciseId: 'disanje',
          exerciseName: 'Disanje',
          sets: const [
            WorkoutSet(id: 'draft-note', notes: 'Synthetic draft note'),
          ],
        ),
      ]),
    );
    await openApp(tester, const Size(390, 844), store: store);
    await tapVisible(tester, find.text('Trening'));
    expect(find.text('Disanje'), findsOneWidget);
    await tapVisible(tester, find.byTooltip('Prikaži serije · Disanje'));
    expect(input('kg'), findsNothing);
    expect(
      tester.widget<TextField>(input('Bilješka')).controller!.text,
      'Synthetic draft note',
    );
    await enter(tester, input('Bilješka'), 'Synthetic edited note');
    await tapVisible(tester, find.text('Završi trening'));
    final history = await repository.loadHistory();
    expect(
      history.first.exercises.single.sets.single.notes,
      'Synthetic edited note',
    );
    expect(
      history.last.exercises.single.sets.single.notes,
      'Synthetic historical note',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Larger system text still permits navigation on a small phone', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openApp(tester, const Size(320, 568));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    expect(find.text('Osobni profil'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
