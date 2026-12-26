import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:gymlog/features/workout/workout_controller.dart';
import 'package:gymlog/features/workout/workout_draft.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_session.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_workout_store.dart';

Finder input(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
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
      expect(find.text('Težina: — · Ponavljanja: 0'), findsOneWidget);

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
    testWidgets('Compact workout is one row at $size and restores slot gaps', (
      tester,
    ) async {
      final store = MemoryWorkoutStore();
      await openApp(tester, size, store: store);
      await tapVisible(tester, find.text('Otvori trening'));
      await tapVisible(tester, find.text('Započni trening'));
      await tapVisible(tester, find.text('Dodaj vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Čučanj'));
      await tapVisible(tester, find.text('Potvrdi odabir (1)'));

      final name = tester.getCenter(find.text('Čučanj'));
      for (final label in ['kg', '1', '2', '3', '4']) {
        expect(tester.getCenter(input(label)).dy, closeTo(name.dy, 1));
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
      expect(find.text('Težina: 12,5 kg · Ponavljanja: 0'), findsOneWidget);
      expect(find.text('Serija 2'), findsNothing);
      expect(tester.takeException(), isNull);
    });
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
      expect(find.text('Težina: 20 kg · Ponavljanja: 4,5'), findsOneWidget);
      expect(find.text('Težina: 20 kg · Ponavljanja: 7,25'), findsOneWidget);
      expect(find.text('Težina: 20 kg · Ponavljanja: 4'), findsOneWidget);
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
      expect(find.text('Serije: 6'), findsOneWidget);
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

  testWidgets('Cardio uses four second slots, eight intervals and prefill', (
    tester,
  ) async {
    final store = MemoryWorkoutStore();
    await openApp(tester, const Size(390, 844), store: store);
    await startExercise(tester, 'Air bike');
    expect(input('kg'), findsNothing);
    for (var i = 1; i <= 4; i++) {
      await enter(tester, input('$i s'), i == 1 ? '1:15' : '20');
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
    expect(find.text('Serije: 8'), findsOneWidget);
    await tapVisible(tester, find.byTooltip('Prikaži serije · Air bike'));
    expect(input('Trajanje (s ili min:sek)'), findsNWidgets(8));
    expect(
      tester
          .widget<TextField>(input('Trajanje (s ili min:sek)').first)
          .controller!
          .text,
      '75',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Carry retains total kg and unknown or recorded equipment metadata',
    (tester) async {
      final store = MemoryWorkoutStore();
      await openApp(tester, const Size(390, 844), store: store);
      await startExercise(tester, "Farmer's carry");
      await enter(tester, input('kg'), '48');
      await enter(tester, input('1 s'), '0:40');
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
    'Isometric permits seconds and external load, and mobility notes-only',
    (tester) async {
      final store = MemoryWorkoutStore();
      await openApp(tester, const Size(390, 844), store: store);
      await startExercise(tester, 'Wall sit');
      await enter(tester, input('kg'), '12,5');
      await enter(tester, input('1 s'), '45');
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
      await tapVisible(
        tester,
        find.widgetWithText(CheckboxListTile, 'Disanje'),
      );
      await tapVisible(tester, find.text('Potvrdi odabir (1)'));
      expect(input('kg'), findsNothing);
      await tapVisible(tester, find.byTooltip('Prikaži serije · Disanje'));
      await tapVisible(tester, find.text('Dodaj seriju'));
      await enter(tester, input('Bilješka'), 'Synthetic notes only');
      await tapVisible(tester, find.text('Završi trening'));
      final history = await LocalWorkoutRepository(store: store).loadHistory();
      final note = history.first.exercises.single.sets.single;
      expect(note.notes, 'Synthetic notes only');
      expect(note.durationSeconds, isNull);
      expect(tester.takeException(), isNull);
    },
  );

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
