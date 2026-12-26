import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:gymlog/features/health/health_record.dart';
import 'package:gymlog/features/health/health_store.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/workout/workout_controller.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_workout_store.dart';
import 'widget_test.dart' show input, tapVisible;

void main() {
  testWidgets(
    'Separate body and KF1 entry, history, charts and local persistence',
    (tester) async {
      final stores = <String, MemoryWorkoutStore>{};
      MemoryWorkoutStore store(String key) =>
          stores.putIfAbsent(key, MemoryWorkoutStore.new);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            scopedStoreFactoryProvider.overrideWithValue(store),
            workoutRepositoryProvider.overrideWithValue(
              LocalWorkoutRepository(store: store('local-only')),
            ),
          ],
          child: const GymLog(),
        ),
      );
      await tester.pumpAndSettle();
      await tapVisible(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Napredak'),
        ),
      );
      await tapVisible(tester, find.text('Mjerenja'));
      expect(find.text('Tjelesna mjerenja'), findsOneWidget);
      await tapVisible(tester, find.text('Dodaj mjerenje'));
      await tester.enterText(input('Tjelesna težina (kg)'), '81,25');
      await tester.pumpAndSettle();
      await tester.ensureVisible(input('Tjelesna mast (%)'));
      await tester.enterText(input('Tjelesna mast (%)'), '16.5');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Spremi zapis'));
      expect(find.text('Tjelesna težina (kg)'), findsOneWidget);
      expect(find.text('Zadnje mjerenje: 81,25 kg'), findsOneWidget);
      final health = HealthStore(
        store(healthStorageKey(null, null, null)),
        signedIn: false,
        check: () {},
      );
      expect(
        (await health.read()).records.single.number('bodyFatPercent'),
        16.5,
      );
      expect(
        await LocalWorkoutRepository(store: store('local-only')).loadHistory(),
        isEmpty,
      );
      await tapVisible(tester, find.text('Testovi'));
      expect(find.text('Testovi kondicije'), findsOneWidget);
      await tapVisible(tester, find.text('Dodaj test'));
      expect(
        tester.widget<TextField>(input('Naziv testa')).controller!.text,
        'KF1',
      );
      await tester.ensureVisible(input('Najveća brzina (km/h)'));
      await tester.enterText(input('Najveća brzina (km/h)'), '12,5');
      await tester.pumpAndSettle();
      await tester.ensureVisible(input('Trajanje (s ili min:sek)'));
      await tester.enterText(input('Trajanje (s ili min:sek)'), '1:15');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Spremi zapis'));
      final records = (await health.read()).records;
      expect(records.length, 2);
      final fitness = records.singleWhere((r) => r.kind == HealthKind.fitness);
      expect(fitness.text('testName'), 'KF1');
      expect(fitness.number('maxSpeedKmh'), 12.5);
      expect(fitness.number('durationSeconds'), 75);
      expect(fitness.number('vo2Max'), isNull);
      await tapVisible(tester, find.text('Mjerenja'));
      expect(find.text('Zadnje mjerenje: 81,25 kg'), findsOneWidget);
      expect(find.text('Zadnje mjerenje: 12,5 km/h'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
