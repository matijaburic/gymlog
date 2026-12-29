import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/sync/workout_sync.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/custom_catalog_store.dart';
import 'package:gymlog/features/workout/workout_session.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_workout_store.dart';
import 'widget_test.dart' show input, tapVisible;

WorkoutSession _completed(String id, String notes, num repetitions) =>
    WorkoutSession(
      id: id,
      notes: notes,
      startedAt: DateTime.utc(2020, 1, 1),
      completedAt: DateTime.utc(2020, 1, 1, 1),
      exercises: [
        WorkoutExercise(
          exerciseId: 'bench-press',
          exerciseName: 'Bench press',
          sets: [
            WorkoutSet(id: '$id-set', weightKg: 20, repetitions: repetitions),
          ],
        ),
      ],
    );

void main() {
  testWidgets(
    'Bootstrap failure opens only existing local scope and permits offline editing',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 920);
      addTearDown(tester.view.reset);
      final local = MemoryWorkoutStore()
        ..seed(_completed('local-session', 'Synthetic local history', 4.5));
      final accountA = MemoryWorkoutStore()
        ..seed(_completed('account-a', 'Synthetic private account A', 9));
      final accountB = MemoryWorkoutStore()
        ..seed(_completed('account-b', 'Synthetic private account B', 12));
      await accountA.writeAdmission(true);
      await accountB.writeAdmission(true);
      final scopes = <String>[];
      final localCatalog = MemoryWorkoutStore();
      final catalogKey = customCatalogStorageKey(null, null, null);
      final stores = {
        'local-only': local,
        catalogKey: localCatalog,
        accountStorageKey('firebase', 'synthetic-project', 'A'): accountA,
        accountStorageKey('firebase', 'synthetic-project', 'B'): accountB,
      };
      final localBefore = await local.readRecords();
      final aBefore = await accountA.readRecords();
      final bBefore = await accountB.readRecords();
      final aDraftBefore = await accountA.readDraft();
      final bDraftBefore = await accountB.readDraft();
      // Existing local draft must also survive the failed credential bootstrap.
      final repository = LocalWorkoutRepository(store: local);
      final draft = await repository.loadDraft();
      expect(draft.draft, isNull);

      Future<void> open() async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              backendBootstrapProvider.overrideWithValue((
                configured: true,
                backend: null,
              )),
              scopedStoreFactoryProvider.overrideWithValue((scope) {
                scopes.add(scope);
                return stores[scope]!;
              }),
            ],
            child: const GymLog(),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(GymLog)),
      );
      expect(
        container.read(accountProvider).status,
        AccountStatus.configurationError,
      );
      expect(container.read(workoutAccessProvider)!.uid, isNull);
      expect(container.read(workoutSyncProvider), isNull);
      expect(scopes, ['local-only']);
      await tapVisible(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Povijest'),
        ),
      );
      expect(
        find.textContaining('Prikazuju se samo lokalni treninzi'),
        findsOneWidget,
      );
      expect(find.text('Još nema treninga'), findsNothing);
      await tapVisible(tester, find.byType(ExpansionTile).first);
      expect(find.text('Synthetic local history'), findsOneWidget);
      expect(find.text('Synthetic private account A'), findsNothing);
      expect(find.text('Synthetic private account B'), findsNothing);
      expect(await local.readRecords(), localBefore);

      await tapVisible(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Trening'),
        ),
      );
      await tapVisible(tester, find.text('Započni trening'));
      await tapVisible(tester, find.text('Dodaj vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'bench press');
      await tester.pumpAndSettle();
      await tapVisible(
        tester,
        find.widgetWithText(CheckboxListTile, 'Bench press'),
      );
      await tapVisible(tester, find.text('Potvrdi odabir (1)'));
      expect(tester.widget<TextField>(input('1')).controller!.text, '4,5');
      await tester.enterText(input('1'), '7.5');
      await tester.pumpAndSettle();
      final saved = await local.readDraft();
      expect(saved.id, isNotNull);
      expect(
        (await repository.loadDraft())
            .draft!
            .session
            .exercises
            .single
            .sets
            .single
            .repetitions,
        7.5,
      );
      // Restart with the same failed bootstrap and verify persisted draft/history.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await open();
      await tapVisible(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Trening'),
        ),
      );
      expect(tester.widget<TextField>(input('1')).controller!.text, '7.5');
      expect(await local.readDraft(), saved);
      expect(await local.readRecords(), localBefore);
      expect(await accountA.readRecords(), aBefore);
      expect(await accountB.readRecords(), bBefore);
      expect(await accountA.readDraft(), aDraftBefore);
      expect(await accountB.readDraft(), bDraftBefore);
      expect(await accountA.readAdmission(), isTrue);
      expect(await accountB.readAdmission(), isTrue);
      expect(scopes.where((scope) => scope == 'local-only'), hasLength(2));
      expect(scopes.toSet(), {'local-only', catalogKey});
      expect(await localCatalog.readRecords(), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
