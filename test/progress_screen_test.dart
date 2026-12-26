import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:gymlog/core/backend.dart';
import 'package:gymlog/features/progress/progress_chart.dart';
import 'package:gymlog/features/progress/exercise_progress.dart';
import 'package:gymlog/features/sync/account_controller.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/workout_session.dart';
import 'package:material_ui/material_ui.dart';

import 'exercise_progress_test.dart' show session;
import 'support/memory_workout_store.dart';
import 'widget_test.dart' show input, openApp, tapVisible;
import 'workout_sync_test.dart' show FakeAccounts, FakeRemote;

Future<void> openProgress(WidgetTester tester) async {
  await tapVisible(
    tester,
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Napredak'),
    ),
  );
}

Future<void> chooseSquat(WidgetTester tester) async {
  await tapVisible(tester, find.text('Odaberi vježbu'));
  await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
  await tester.pumpAndSettle();
  expect(find.text('Bench press'), findsNothing);
  final squat = find.byKey(const ValueKey('cucanj'));
  if (squat.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      squat,
      100,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
  }
  await tapVisible(tester, squat);
}

void main() {
  for (final size in [const Size(320, 568), const Size(1440, 900)]) {
    testWidgets('Search, actual charts, comparisons and no data at $size', (
      tester,
    ) async {
      final store = MemoryWorkoutStore()
        ..seed(
          session('a', 1, [
            const WorkoutSet(id: '1', weightKg: 50, repetitions: 10),
          ]),
        )
        ..seed(
          session('b', 2, [
            const WorkoutSet(id: '2', weightKg: 52.5, repetitions: 8.5),
            const WorkoutSet(id: '3', weightKg: 40, repetitions: 12.25),
          ]),
        );
      await openApp(tester, size, store: store);
      await openProgress(tester);
      await chooseSquat(tester);

      expect(find.text('52,5 kg · 20,75 pon. ukupno'), findsOneWidget);
      expect(find.text('50 kg · 10 pon. ukupno'), findsOneWidget);
      // The maximum-weight personal record keeps the actual best-set reps.
      expect(find.text('52,5 kg · 8,5 pon.'), findsWidgets);
      expect(find.text('50 kg · 10 pon.'), findsWidgets);
      expect(find.text('+2,5 kg'), findsOneWidget);
      expect(find.text('+5%'), findsOneWidget);
      expect(find.text('12,25 pon.'), findsOneWidget);
      expect(find.byType(ProgressChart), findsNWidgets(2));
      final repsChart = find.byWidgetPredicate(
        (widget) => widget is ProgressChart && widget.repetitions,
      );
      final chart = tester.widget<ProgressChart>(repsChart);
      expect(chart.points.map((point) => point.totalRepetitions), [10, 20.75]);
      final canvas = find.byKey(const ValueKey('total-reps-plot'));
      await tester.ensureVisible(canvas);
      await tester.pumpAndSettle();
      final rect = tester.getRect(canvas);
      final positions = progressChartPositions(
        chart.points.map((point) => point.totalRepetitions).toList(),
        chart.points.map((point) => point.completedAt).toList(),
        rect.size,
      );
      await tester.tapAt(rect.topLeft + positions.last!);
      await tester.pumpAndSettle();
      expect(find.text('Ukupno ponavljanja: 20,75'), findsOneWidget);
      expect(find.text('Težina: 52,5 kg · Ponavljanja: 8,5'), findsOneWidget);
      expect(find.text('Težina: 40 kg · Ponavljanja: 12,25'), findsOneWidget);
      expect(find.text('Serija 1'), findsOneWidget);
      expect(find.text('Serija 2'), findsOneWidget);
      await tapVisible(tester, find.byTooltip('Zatvori serije'));

      final weightCanvas = find.byKey(const ValueKey('weight-plot'));
      await tester.ensureVisible(weightCanvas);
      await tester.pumpAndSettle();
      final weightRect = tester.getRect(weightCanvas);
      final weightPositions = progressChartPositions(
        chart.points.map((point) => point.weightKg).toList(),
        chart.points.map((point) => point.completedAt).toList(),
        weightRect.size,
      );
      await tester.tapAt(weightRect.topLeft + weightPositions.last!);
      await tester.pumpAndSettle();
      expect(find.text('Ukupno ponavljanja: 20,75'), findsOneWidget);
      expect(find.text('Težina: 52,5 kg · Ponavljanja: 8,5'), findsOneWidget);
      expect(find.text('Težina: 40 kg · Ponavljanja: 12,25'), findsOneWidget);
      await tapVisible(tester, find.byTooltip('Zatvori serije'));
      expect(tester.takeException(), isNull);

      await tapVisible(tester, find.text('Čučanj'));
      await tester.enterText(input('Pretraži vježbe'), 'BENCH PRESS');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const ValueKey('bench-press')));
      expect(find.text('Još nema podataka'), findsOneWidget);
      expect(find.text('52,5 kg · 8,5 pon.'), findsNothing);
      expect(find.byType(ProgressChart), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Cardio metric tap displays intervals and clearly labels partial totals',
    (tester) async {
      final store = MemoryWorkoutStore()
        ..seed(
          session('a', 1, const [
            WorkoutSet(
              id: '1',
              durationSeconds: 75,
              restSeconds: 30,
              cadenceRpm: 80,
              distanceMeters: 100,
            ),
            WorkoutSet(id: '2', durationSeconds: 15, speedKmh: 12),
            WorkoutSet(id: '3', cadenceRpm: 90),
          ], exerciseId: 'air-bike'),
        )
        ..seed(
          session('b', 3, const [
            WorkoutSet(id: '4', speedKmh: 9.5),
          ], exerciseId: 'air-bike'),
        );
      await openApp(tester, const Size(390, 844), store: store);
      await openProgress(tester);
      await tapVisible(tester, find.text('Odaberi vježbu'));
      await tester.enterText(input('Pretraži vježbe'), 'Air bike');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const ValueKey('air-bike')));
      expect(find.text('Ukupno aktivno trajanje (s)'), findsOneWidget);
      expect(find.text('Najveća zapisana brzina (km/h)'), findsOneWidget);
      expect(find.text('Ukupna udaljenost (m)'), findsOneWidget);
      expect(find.text('Najveća zapisana kadenca (RPM)'), findsOneWidget);
      expect(find.text('Najveća težina (kg)'), findsNothing);
      final chart = tester.widget<ProgressChart>(
        find.byWidgetPredicate(
          (w) =>
              w is ProgressChart && w.metric == ProgressMetric.activeDuration,
        ),
      );
      expect(
        chart.points.map(
          (p) => p.metrics[ProgressMetric.activeDuration]?.value,
        ),
        [90, null],
      );
      final canvas = find.byKey(const ValueKey('activeDuration-plot'));
      await tester.ensureVisible(canvas);
      await tester.pumpAndSettle();
      final rect = tester.getRect(canvas);
      final positions = progressChartPositions(
        chart.points
            .map((p) => p.metrics[ProgressMetric.activeDuration]?.value)
            .toList(),
        chart.points.map((p) => p.completedAt).toList(),
        rect.size,
      );
      await tester.tapAt(rect.topLeft + positions.first!);
      await tester.pumpAndSettle();
      expect(
        find.text('Ukupno aktivno trajanje: 90 s (djelomično)'),
        findsOneWidget,
      );
      expect(find.text('Interval 1'), findsOneWidget);
      expect(find.text('Interval 2'), findsOneWidget);
      expect(find.text('Interval 3'), findsOneWidget);
      expect(find.textContaining('Odmor: 30 s'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Large text and missing measurements remain readable', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final store = MemoryWorkoutStore()
      ..seed(
        session('a', 1, [
          const WorkoutSet(id: '1', weightKg: 12.5),
          const WorkoutSet(id: '2', weightKg: 10, repetitions: 8),
        ]),
      )
      ..seed(
        session('b', 2, [
          const WorkoutSet(
            id: '3',
            resistanceMode: ResistanceMode.externalWeight,
            repetitions: 10,
          ),
        ]),
      );
    await openApp(tester, const Size(320, 568), store: store);
    await openProgress(tester);
    await chooseSquat(tester);
    expect(find.text('12,5 kg · 8 pon. ukupno (djelomično)'), findsOneWidget);
    expect(find.text('10 pon. ukupno · težina nije zapisana'), findsOneWidget);
    expect(find.text('12,5 kg · — pon.'), findsWidgets);
    expect(find.text('10 pon. · težina nije zapisana'), findsWidgets);
    expect(find.text('0 kg · 10 pon.'), findsNothing);
    final weightChart = tester.widget<ProgressChart>(
      find.byWidgetPredicate(
        (widget) => widget is ProgressChart && !widget.repetitions,
      ),
    );
    expect(weightChart.points.map((point) => point.weightKg), [12.5, null]);
    expect(weightChart.points.map((point) => point.repetitions), [null, 10]);
    expect(weightChart.points.map((point) => point.totalRepetitions), [8, 10]);
    await tester.ensureVisible(find.text('Rezultati po treningu'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Resistance selector separates records and suppresses unknown-level comparisons',
    (tester) async {
      final store = MemoryWorkoutStore()
        ..seed(
          session('a', 1, [
            const WorkoutSet(
              id: '1',
              resistanceMode: ResistanceMode.bodyweight,
              repetitions: 8,
            ),
            const WorkoutSet(
              id: '2',
              resistanceMode: ResistanceMode.assisted,
              assistanceKg: 20,
              repetitions: 15,
            ),
          ]),
        )
        ..seed(
          session('b', 2, [
            const WorkoutSet(
              id: '3',
              resistanceMode: ResistanceMode.assisted,
              assistanceKg: 40,
              repetitions: 40,
            ),
            const WorkoutSet(
              id: '4',
              resistanceMode: ResistanceMode.assisted,
              repetitions: 99,
            ),
            const WorkoutSet(
              id: '5',
              resistanceMode: ResistanceMode.assisted,
              repetitions: 77,
            ),
          ]),
        );
      await openApp(tester, const Size(320, 568), store: store);
      await openProgress(tester);
      await chooseSquat(tester);
      final selector = find.byType(DropdownButton<ProgressVariant>);
      expect(selector, findsOneWidget);
      await tapVisible(tester, selector);
      await tapVisible(tester, find.text('Vlastita težina').last);
      expect(find.text('23 pon. ukupno'), findsOneWidget);
      expect(
        find.text('216 pon. ukupno · Varijanta nije zabilježena'),
        findsOneWidget,
      );
      expect(find.text('8 pon.'), findsWidgets);
      expect(find.text('40 pon.'), findsNothing);
      expect(find.text('99 pon.'), findsNothing);
      final chart = tester.widget<ProgressChart>(find.byType(ProgressChart));
      expect(chart.points.map((p) => p.repetitions), [8, null]);
      await tapVisible(tester, selector);
      await tapVisible(tester, find.text('Asistirano · pomoć 20 kg').last);
      expect(find.text('23 pon. ukupno'), findsOneWidget);
      expect(
        find.text('216 pon. ukupno · Varijanta nije zabilježena'),
        findsOneWidget,
      );
      expect(find.text('15 pon.'), findsWidgets);
      expect(find.text('40 pon.'), findsNothing);
      await tapVisible(tester, selector);
      await tapVisible(
        tester,
        find.text('Asistirano · pomoć nije zapisana · bez usporedbe').last,
      );
      expect(find.text('Osobni rekordi'), findsNothing);
      expect(find.text('Zapisi treninga'), findsOneWidget);
      expect(find.text('216 pon. ukupno'), findsOneWidget);
      expect(find.text('99 / 77 pon. po serijama'), findsWidgets);
      expect(
        tester.widget<ProgressChart>(find.byType(ProgressChart)).comparable,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Comparison distinguishes explicit zero and missing totals', (
    tester,
  ) async {
    final store = MemoryWorkoutStore()
      ..seed(session('a', 1, [const WorkoutSet(id: '1', weightKg: 12)]))
      ..seed(
        session('b', 2, [
          const WorkoutSet(id: '2', weightKg: 12.5, repetitions: 0),
        ]),
      );
    await openApp(tester, const Size(390, 844), store: store);
    await openProgress(tester);
    await chooseSquat(tester);
    expect(find.text('12 kg · — pon. ukupno'), findsOneWidget);
    expect(find.text('12,5 kg · 0 pon. ukupno'), findsOneWidget);
    expect(find.text('12,5 kg · 0 pon.'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('History failure is explicit and retry restores empty state', (
    tester,
  ) async {
    final store = MemoryWorkoutStore()..failHistory = true;
    await openApp(tester, const Size(390, 844), store: store);
    await openProgress(tester);
    expect(find.text('Napredak nije dostupan'), findsOneWidget);
    store.failHistory = false;
    await tapVisible(tester, find.text('Pokušaj ponovno'));
    expect(find.text('Još nema podataka'), findsOneWidget);
  });

  testWidgets('Account gate and account switching do not reuse old analytics', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 920);
    addTearDown(tester.view.reset);
    final auth = _ProgressAccounts();
    addTearDown(auth.identities.close);
    final storeA = MemoryWorkoutStore()
      ..completionState = WorkoutSyncState.confirmed
      ..seed(
        session('a', 1, [
          const WorkoutSet(id: '1', weightKg: 42, repetitions: 7),
          const WorkoutSet(
            id: 'band-a',
            resistanceMode: ResistanceMode.band,
            resistanceBand: 'Synthetic account A band',
            repetitions: 14,
          ),
        ]),
      )
      ..completionState = WorkoutSyncState.conflict
      ..seed(
        session('conflict', 2, [
          const WorkoutSet(id: '2', weightKg: 999, repetitions: 7),
        ]),
      );
    final storeB = MemoryWorkoutStore()
      ..completionState = WorkoutSyncState.confirmed
      ..seed(
        session('b', 3, [
          const WorkoutSet(id: '3', weightKg: 25, repetitions: 6),
        ]),
      );
    final stores = {
      accountStorageKey('emulator', 'demo-gymlog', 'A'): storeA,
      accountStorageKey('emulator', 'demo-gymlog', 'B'): storeB,
    };
    final remote = FakeRemote();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendBootstrapProvider.overrideWithValue((
            configured: true,
            backend: (
              environment: 'emulator',
              project: 'demo-gymlog',
              accounts: auth,
              workouts: remote,
            ),
          )),
          scopedStoreFactoryProvider.overrideWithValue(
            (scope) => stores[scope] ?? MemoryWorkoutStore(),
          ),
        ],
        child: const GymLog(),
      ),
    );
    auth.emit(null);
    await tester.pumpAndSettle();
    await openProgress(tester);
    expect(find.text('Otvori profil'), findsOneWidget);
    expect(find.text('Odaberi vježbu'), findsNothing);

    auth.emit('A');
    await tester.pumpAndSettle();
    await chooseSquat(tester);
    expect(find.text('42 kg · 21 pon. ukupno'), findsOneWidget);
    expect(find.text('42 kg · 7 pon.'), findsWidgets);
    expect(find.text('999 kg · 7 pon.'), findsNothing);
    expect(
      find.text('Treninzi sa sukobom zapisa nisu uključeni u napredak.'),
      findsOneWidget,
    );

    await tapVisible(tester, find.byKey(const ValueKey('a')));
    expect(find.text('Ukupno ponavljanja: 21'), findsOneWidget);
    expect(
      find.textContaining('Traka: Synthetic account A band'),
      findsOneWidget,
    );
    await tapVisible(tester, find.byType(DropdownButton<ProgressVariant>));
    expect(
      find.text('Elastična traka · Synthetic account A band'),
      findsWidgets,
    );
    auth.emit('B');
    await tester.pumpAndSettle();
    expect(
      find.text('Elastična traka · Synthetic account A band'),
      findsNothing,
    );
    expect(find.text('42 kg · 21 pon. ukupno'), findsNothing);
    expect(find.text('42 kg · 7 pon.'), findsNothing);
    expect(find.text('Ukupno ponavljanja: 21'), findsNothing);
    expect(
      find.textContaining('Traka: Synthetic account A band'),
      findsNothing,
    );
    expect(find.byType(ProgressChart), findsNothing);
    await chooseSquat(tester);
    expect(find.text('25 kg · 6 pon.'), findsWidgets);
    expect(find.text('42 kg · 21 pon. ukupno'), findsNothing);
    expect(find.text('42 kg · 7 pon.'), findsNothing);
    auth.emit(null);
    await tester.pumpAndSettle();
    expect(find.text('Otvori profil'), findsOneWidget);
    expect(find.text('25 kg · 6 pon.'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _ProgressAccounts extends FakeAccounts {
  final identities = StreamController<AccountIdentity?>.broadcast();

  void emit(String? user) {
    uid = user;
    identities.add(
      user == null
          ? null
          : (uid: user, email: '$user@example.test', verified: true),
    );
  }

  @override
  Stream<AccountIdentity?> watchIdentity() => identities.stream;
}
