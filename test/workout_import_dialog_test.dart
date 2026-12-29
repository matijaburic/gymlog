import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/workout/custom_catalog_store.dart';
import 'package:gymlog/features/workout/workout_controller.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_workout_store.dart';
import 'widget_test.dart' show input, tapVisible;

void main() {
  testWidgets(
    'paste, preview, confirm, create and reuse exercise in local History and Training',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final stores = <String, MemoryWorkoutStore>{
        'local-only': MemoryWorkoutStore(),
      };
      final history = stores['local-only']!;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutRepositoryProvider.overrideWithValue(
              LocalWorkoutRepository(store: history),
            ),
            scopedStoreFactoryProvider.overrideWithValue(
              (key) => stores.putIfAbsent(key, MemoryWorkoutStore.new),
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
          matching: find.text('Povijest'),
        ),
      );
      await tapVisible(tester, find.text('Uvezi treninge'));
      await tester.enterText(
        input('Popis treninga'),
        '14.10.2020.\nSynthetic press 40x8;7.5\nAir bike s=30 rpm=45 rest=20',
      );
      await tapVisible(tester, find.text('Pripremi pregled'));
      expect(find.text('Vježba nije pronađena u katalogu.'), findsOneWidget);
      expect(await history.readRecords(), isEmpty);
      await tapVisible(tester, find.text('Ispravi / odaberi vježbu').first);
      await tapVisible(tester, find.text('Dodaj novu vježbu'));
      await tapVisible(
        tester,
        find.byKey(const ValueKey('import-measurement-profile')),
      );
      await tapVisible(tester, find.text('Snaga (kg i ponavljanja)').last);
      await tapVisible(
        tester,
        find.byKey(const ValueKey('import-muscle-group')),
      );
      await tapVisible(tester, find.text('Prsa').last);
      await tapVisible(tester, find.text('Primijeni ispravak'));
      expect(await history.readRecords(), isEmpty);
      final catalog = stores[customCatalogStorageKey(null, null, null)]!;
      expect(await catalog.readRecords(), isEmpty);
      await tapVisible(tester, find.text('Nastavi na potvrdu'));
      await tapVisible(tester, find.text('Potvrdi uvoz'));
      final saved = await LocalWorkoutRepository(store: history).loadHistory();
      expect(saved, hasLength(1));
      expect(saved.single.exercises.first.exerciseName, 'Synthetic press');
      expect(saved.single.exercises.first.sets.map((set) => set.repetitions), [
        8,
        7.5,
      ]);
      expect(saved.single.exercises.last.sets.single.cadenceRpm, 45);
      expect(saved.single.exercises.last.sets.single.restSeconds, 20);
      expect(await catalog.readRecords(), hasLength(1));
      await tapVisible(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Trening'),
        ),
      );
      await tapVisible(tester, find.text('Započni trening'));
      await tapVisible(tester, find.text('Dodaj vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'Synthetic press');
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(CheckboxListTile, 'Synthetic press'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
