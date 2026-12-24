import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:gymlog/features/workout/workout_controller.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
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

Future<void> openApp(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        workoutRepositoryProvider.overrideWithValue(
          LocalWorkoutRepository(store: MemoryWorkoutStore()),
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
      Localizations.localeOf(
        tester.element(find.byType(Scaffold)),
      ).languageCode,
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
      expect(find.widgetWithText(ListTile, 'Čučanj'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Trčanje'), findsOneWidget);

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
      expect(find.widgetWithText(ListTile, 'Trčanje'), findsOneWidget);

      await tester.tap(find.text('Uredi odabir vježbi'));
      await tester.pumpAndSettle();
      await tester.enterText(input('Pretraži vježbe'), 'TRCANJE');
      await tester.pumpAndSettle();
      await tester.tap(running);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Potvrdi odabir (1)'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Trčanje'), findsNothing);
      expect(find.widgetWithText(ListTile, 'Čučanj'), findsOneWidget);

      await tester.tap(find.text('Profil'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trening'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Čučanj'), findsOneWidget);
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
      expect(find.text('Unesi mjerenje ili ukloni seriju.'), findsOneWidget);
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
      expect(tester.widget<TextField>(repetitions).controller!.text, '0');
      await tapVisible(tester, find.byTooltip('Ukloni vježbu Čučanj'));
      await tapVisible(tester, find.text('Ukloni'));
      expect(repetitions, findsNothing);
      await tapVisible(tester, find.text('Dodaj vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Čučanj'));
      await tapVisible(tester, find.text('Potvrdi odabir (1)'));
      expect(tester.widget<TextField>(repetitions).controller!.text, '0');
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
