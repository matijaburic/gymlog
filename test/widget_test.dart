import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openApp(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const ProviderScope(child: GymLog()));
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

  for (final size in [const Size(320, 568), const Size(1440, 900)]) {
    testWidgets('Home action opens workout at $size', (tester) async {
      await openApp(tester, size);
      await tester.tap(find.text('Otvori trening'));
      await tester.pumpAndSettle();
      expect(find.text('Tvoj prostor za trening'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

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
