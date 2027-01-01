import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:gymlog/features/programs/template_store.dart';
import 'package:gymlog/features/programs/workout_template.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/workout_controller.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_session.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_workout_store.dart';
import 'widget_test.dart' show input, tapVisible;

WorkoutTemplate plan({String id = 'template', String name = 'Synthetic A'}) =>
    WorkoutTemplate(
      id: id,
      name: name,
      exercises: [
        WorkoutExercise(
          exerciseId: 'bench-press',
          exerciseName: 'Bench press',
          sets: const [
            WorkoutSet(
              id: '1',
              weightKg: 50,
              repetitions: 7.5,
              restSeconds: 30,
            ),
          ],
        ),
        WorkoutExercise(
          exerciseId: 'air-bike',
          exerciseName: 'Air bike',
          sets: const [
            WorkoutSet(
              id: '2',
              durationSeconds: 75,
              distanceMeters: 80,
              restSeconds: 10,
            ),
          ],
        ),
      ],
    );

void main() {
  test('templates remain separate, exact, re-orderable, immutable and archived via CAS', () async {
    final memory = MemoryWorkoutStore();
    final otherMemory = MemoryWorkoutStore();
    var admitted = true;
    final store = TemplateStore(memory, () {
      if (!admitted) throw StateError('closed');
    });
    final other = TemplateStore(otherMemory, () {});
    final original = plan();
    await store.save(original);
    expect(await other.read(), isEmpty);
    final revised = original.copy(
      name: 'Changed',
      exercises: original.exercises.reversed,
    );
    await store.save(revised, expected: original);
    await expectLater(
      store.save(original.copy(name: 'Stale'), expected: original),
      throwsA(isA<StaleWorkout>()),
    );
    final duplicate = revised.copy(id: 'duplicate', name: 'Different');
    await store.save(duplicate);
    await store.save(revised.copy(archived: true), expected: revised);
    final reopened = TemplateStore(memory, () {});
    final records = await reopened.read();
    expect(records.singleWhere((t) => t.id == 'template').archived, isTrue);
    expect(
      records
          .singleWhere((t) => t.id == 'duplicate')
          .exercises
          .first
          .sets
          .first
          .durationSeconds,
      75,
    );
    expect(original.exercises.first.sets.first.repetitions, 7.5);
    expect(
      templateStorageKey('firebase', 'project', 'a'),
      isNot(templateStorageKey('firebase', 'project', 'b')),
    );
    expect(
      templateStorageKey('firebase', 'project', 'a'),
      isNot(templateStorageKey(null, null, null)),
    );
    admitted = false;
    await expectLater(store.read(), throwsStateError);
  });

  test(
    'two library views reject an edited, archived or missing selection',
    () async {
      final memory = MemoryWorkoutStore();
      final first = TemplateStore(memory, () {});
      final second = TemplateStore(memory, () {});
      final original = plan();
      await expectLater(
        first.requireCurrent(original),
        throwsA(isA<StaleWorkout>()),
      );
      await second.save(original);
      await first.requireCurrent(original);
      final revised = original.copy(name: 'Revised');
      await second.save(revised, expected: original);
      await expectLater(
        first.requireCurrent(original),
        throwsA(isA<StaleWorkout>()),
      );
      await first.requireCurrent(revised);
      await second.save(revised.copy(archived: true), expected: revised);
      await expectLater(
        first.requireCurrent(revised),
        throwsA(isA<StaleWorkout>()),
      );
    },
  );

  testWidgets(
    'stale library dialog refreshes instead of starting archived template',
    (tester) async {
      final memory = MemoryWorkoutStore();
      final templates = MemoryWorkoutStore();
      final library = TemplateStore(templates, () {});
      final original = plan();
      await library.save(original);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 900);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutRepositoryProvider.overrideWithValue(
              LocalWorkoutRepository(store: memory),
            ),
            scopedStoreFactoryProvider.overrideWithValue((_) => templates),
          ],
          child: const GymLog(),
        ),
      );
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Trening').last);
      await tapVisible(tester, find.text('Predlošci treninga'));
      await TemplateStore(
        templates,
        () {},
      ).save(original.copy(archived: true), expected: original);
      await tapVisible(tester, find.text('Započni iz predloška'));
      expect(find.text('Nema predložaka.'), findsOneWidget);
      expect(
        (await LocalWorkoutRepository(store: memory).loadDraft()).draft,
        isNull,
      );
    },
  );

  test(
    'start atomically captures the plan and never saves it as actual',
    () async {
      final store = MemoryWorkoutStore();
      final repository = LocalWorkoutRepository(store: store);
      final original = plan();
      final started = await repository.startFromTemplate(
        await repository.loadDraft(),
        original,
      );
      expect(
        started.draft!.session.exercises.every((e) => e.sets.isEmpty),
        isTrue,
      );
      expect(started.draft!.canFinish, isFalse);
      await expectLater(
        repository.finish(started),
        throwsA(isA<InvalidWorkout>()),
      );
      await expectLater(
        Future.sync(() => repository.startFromTemplate(started, original)),
        throwsA(isA<StaleWorkout>()),
      );
      final revisited = await LocalWorkoutRepository(store: store).loadDraft();
      expect(
        revisited
            .draft!
            .plannedTemplate!
            .exercises
            .first
            .sets
            .first
            .repetitions,
        7.5,
      );
      final edited = revisited.draft!.withExercises([
        WorkoutExercise(
          exerciseId: 'bench-press',
          exerciseName: 'Bench press',
          sets: const [
            WorkoutSet(id: 'actual', weightKg: 45, repetitions: 6.5),
          ],
        ),
      ]);
      final saved = await repository.save(revisited, edited);
      expect(saved.draft!.plannedTemplate!.exercises.length, 2);
      await repository.finish(saved);
      final history = await repository.loadHistory();
      expect(history.single.exercises.single.sets.single.repetitions, 6.5);
      expect(
        jsonEncode(history.single.toMap()),
        isNot(contains('plannedTemplate')),
      );
    },
  );

  test('copy completed measurements into targets without rewriting history or copying measured pulse', () {
    final now = DateTime.utc(2025);
    final actual = WorkoutSession(
      id: 'actual',
      startedAt: now,
      completedAt: now,
      exercises: [
        WorkoutExercise(
          exerciseId: 'air-bike',
          exerciseName: 'Air bike',
          sets: const [
            WorkoutSet(
              id: 'a',
              durationSeconds: 75,
              averageHeartRateBpm: 120,
              energyKcal: 20,
              restSeconds: 15,
            ),
          ],
        ),
      ],
    );
    final original = jsonEncode(actual.toMap());
    final copied = WorkoutTemplate.fromCompleted(
      id: 'copy',
      name: 'Copied',
      session: actual,
    );
    expect(copied.exercises.single.sets.single.durationSeconds, 75);
    expect(copied.exercises.single.sets.single.averageHeartRateBpm, isNull);
    expect(copied.exercises.single.sets.single.restSeconds, 15);
    expect(jsonEncode(actual.toMap()), original);
  });

  testWidgets(
    'create, edit, duplicate and archive a planned template through the real UI',
    (tester) async {
      final memory = MemoryWorkoutStore();
      final templates = MemoryWorkoutStore();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 1600);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutRepositoryProvider.overrideWithValue(
              LocalWorkoutRepository(store: memory),
            ),
            scopedStoreFactoryProvider.overrideWithValue((_) => templates),
          ],
          child: const GymLog(),
        ),
      );
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Trening').last);
      await tapVisible(tester, find.text('Predlošci treninga'));
      await tapVisible(tester, find.text('Novi predložak'));
      await tester.enterText(input('Naziv predloška'), 'Synthetic UI');
      await tapVisible(tester, find.text('Odaberi vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'Bench press');
      await tapVisible(tester, find.byKey(const ValueKey('bench-press')));
      await tapVisible(tester, find.text('Potvrdi odabir (1)'));
      await tester.enterText(input('kg').first, '45,5');
      await tester.enterText(input('Pon.').first, '7,5');
      await tapVisible(tester, find.text('Spremi predložak'));
      final library = TemplateStore(templates, () {});
      expect(
        (await library.read()).single.exercises.single.sets.first.repetitions,
        7.5,
      );
      await tapVisible(tester, find.text('Uredi predložak'));
      await tester.enterText(input('Naziv predloška'), 'Synthetic updated');
      await tapVisible(tester, find.text('Spremi predložak'));
      expect((await library.read()).single.name, 'Synthetic updated');
      await tapVisible(tester, find.text('Dupliciraj'));
      await tapVisible(tester, find.text('Spremi predložak'));
      expect((await library.read()).length, 2);
      await tapVisible(tester, find.text('Arhiviraj').first);
      expect((await library.read()).where((t) => t.archived).length, 1);
      await tapVisible(tester, find.text('Prikaži arhivirane'));
      expect(find.text('Vrati'), findsOneWidget);
      expect(
        await LocalWorkoutRepository(store: memory).loadHistory(),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [const Size(390, 844), const Size(1200, 900)]) {
    testWidgets(
      'empty and populated drafts can be cancelled and templates remain accessible at $size',
      (tester) async {
        final memory = MemoryWorkoutStore();
        final templates = MemoryWorkoutStore();
        final repository = LocalWorkoutRepository(store: memory);
        await TemplateStore(templates, () {}).save(plan());
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              workoutRepositoryProvider.overrideWithValue(repository),
              scopedStoreFactoryProvider.overrideWithValue((_) => templates),
            ],
            child: const GymLog(),
          ),
        );
        await tester.pumpAndSettle();
        await tapVisible(tester, find.text('Trening').last);
        await tapVisible(tester, find.text('Započni trening'));
        final empty = await memory.readDraft();
        await tapVisible(tester, find.text('Predlošci treninga'));
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Započni iz predloška'),
              )
              .onPressed,
          isNull,
        );
        await tapVisible(tester, find.text('Uredi predložak'));
        await tester.enterText(input('Naziv predloška'), 'Synthetic edited');
        await tapVisible(tester, find.text('Spremi predložak'));
        expect(
          (await TemplateStore(templates, () {}).read()).single.name,
          'Synthetic edited',
        );
        await tapVisible(tester, find.byTooltip('Zatvori').last);
        expect(await memory.readDraft(), empty);
        await tapVisible(tester, find.text('Odustani od treninga'));
        expect((await repository.loadDraft()).draft, isNull);
        expect(await repository.loadHistory(), isEmpty);
        await tapVisible(tester, find.text('Započni trening'));
        await tapVisible(tester, find.text('Dodaj vježbe'));
        await tester.enterText(input('Pretraži vježbe'), 'Bench press');
        await tapVisible(tester, find.byKey(const ValueKey('bench-press')));
        await tapVisible(tester, find.text('Potvrdi odabir (1)'));
        await tester.enterText(input('kg'), '42,5');
        await tester.enterText(input('1'), '6,5');
        await tester.pumpAndSettle();
        final populated = await memory.readDraft();
        await tapVisible(tester, find.text('Odustani od treninga'));
        await tapVisible(tester, find.text('Nastavi trening'));
        expect(await memory.readDraft(), populated);
        await tapVisible(tester, find.text('Odustani od treninga'));
        await tapVisible(
          tester,
          find.widgetWithText(FilledButton, 'Odustani od treninga'),
        );
        expect((await repository.loadDraft()).draft, isNull);
        expect(await repository.loadHistory(), isEmpty);
        expect(find.text('Započni trening'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final size in [const Size(390, 844), const Size(1200, 900)]) {
    testWidgets(
      'start existing template displays plan and blank actuals at $size',
      (tester) async {
        final memory = MemoryWorkoutStore();
        final templates = MemoryWorkoutStore();
        // A deliberately different local namespace from actual workouts.
        await TemplateStore(templates, () {}).save(plan());
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              workoutRepositoryProvider.overrideWithValue(
                LocalWorkoutRepository(store: memory),
              ),
              scopedStoreFactoryProvider.overrideWithValue((_) => templates),
            ],
            child: const GymLog(),
          ),
        );
        await tester.pumpAndSettle();
        await tapVisible(tester, find.text('Trening').last);
        await tapVisible(tester, find.text('Predlošci treninga'));
        await tapVisible(tester, find.text('Započni iz predloška'));
        expect(find.text('Predložak: Synthetic A · planirano'), findsOneWidget);
        expect(find.text('Planirano · 1 serija'), findsWidgets);
        final current = await LocalWorkoutRepository(store: memory).loadDraft();
        expect(
          current.draft!.session.exercises.every((e) => e.sets.isEmpty),
          isTrue,
        );
        expect(
          tester.widget<TextField>(input('kg').first).controller!.text,
          isEmpty,
        );
        expect(
          await LocalWorkoutRepository(store: memory).loadHistory(),
          isEmpty,
        );
      },
    );
  }
}
