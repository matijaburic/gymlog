import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/android_ime_viewport_guard.dart';
import 'package:gymlog/app/shell.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_workout_store.dart';
import 'widget_test.dart' show openApp, tapVisible, input;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late bool? nativeVisible;
  late bool platformError;
  late bool unsupported;
  late int calls;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    nativeVisible = true;
    platformError = false;
    unsupported = false;
    calls = 0;
    messenger.setMockMethodCallHandler(androidViewportChannel, (call) async {
      expect(call.method, 'imeVisible');
      calls++;
      if (unsupported) throw MissingPluginException();
      if (platformError) throw PlatformException(code: 'test');
      return nativeVisible;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(androidViewportChannel, null);
  });

  Finder mainScroll() => find
      .descendant(of: find.byType(GymShell), matching: find.byType(SafeArea))
      .first;

  double contentBottom(WidgetTester tester) =>
      tester.getRect(mainScroll()).bottom;

  Future<void> staleInset(WidgetTester tester) async {
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    tester.view.padding = const FakeViewPadding(bottom: 0);
    tester.view.viewInsets = const FakeViewPadding(bottom: 270);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Native hidden IME restores all screens even with stale positive Flutter metrics',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final store = MemoryWorkoutStore();
      await openApp(tester, const Size(390, 844), store: store);
      await tapVisible(tester, find.text('Trening'));
      await tapVisible(tester, find.text('Započni trening'));
      await tapVisible(tester, find.text('Dodaj vježbe'));
      await tester.enterText(input('Pretraži vježbe'), 'CUCANJ');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.widgetWithText(CheckboxListTile, 'Čučanj'));
      await tapVisible(tester, find.text('Potvrdi odabir (1)'));
      await tester.enterText(input('kg'), '70');
      await tester.enterText(input('1'), '10');
      await tester.pumpAndSettle();
      final draft = (await LocalWorkoutRepository(
        store: store,
      ).loadDraft()).draft!;
      final normalBottom = contentBottom(tester);
      expect(calls, 0);

      await staleInset(tester);
      final cropped = contentBottom(tester);
      expect(cropped, lessThan(normalBottom - 100));
      expect(tester.view.viewInsets.bottom, 270);
      nativeVisible =
          false; // Native keyboard closed, Flutter metrics did not update.
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(contentBottom(tester), greaterThan(cropped + 150));
      final recovered = contentBottom(tester);
      expect(tester.view.viewInsets.bottom, 270);
      expect(tester.widget<TextField>(input('1')).controller!.text, '10');
      await tapVisible(tester, find.text('Napredak'));
      expect(contentBottom(tester), closeTo(recovered, 1));
      await tapVisible(tester, find.text('Početna'));
      expect(find.text('Pregled'), findsOneWidget);
      expect(contentBottom(tester), closeTo(recovered, 1));
      await tapVisible(tester, find.text('Trening'));
      expect(contentBottom(tester), closeTo(recovered, 1));
      expect(
        (await LocalWorkoutRepository(
          store: store,
        ).loadDraft()).draft!.session.toMap(),
        draft.session.toMap(),
      );

      // Genuine keyboard reopening still reserves its space.
      nativeVisible = true;
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(contentBottom(tester), lessThan(recovered - 100));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      final finishedCalls = calls;
      await tester.pump(const Duration(seconds: 2));
      expect(calls, finishedCalls);
      expect(tester.takeException(), isNull);
    },
    skip: kIsWeb,
  );

  testWidgets(
    'Unknown or failed native signal preserves normal Flutter keyboard avoidance',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await openApp(tester, const Size(390, 844));
      nativeVisible = null;
      await staleInset(tester);
      final cropped = contentBottom(tester);
      nativeVisible = false;
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(contentBottom(tester), greaterThan(cropped + 100));
      platformError = true;
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(contentBottom(tester), closeTo(cropped, 1));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
    },
    skip: kIsWeb,
  );

  testWidgets(
    'A late hidden result cannot override a new positive keyboard inset',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await openApp(tester, const Size(390, 844));
      final lateHidden = Completer<bool>();
      var observed = 0;
      messenger.setMockMethodCallHandler(androidViewportChannel, (call) {
        observed++;
        return observed == 1 ? lateHidden.future : Future.value(true);
      });
      tester.view.viewInsets = const FakeViewPadding(bottom: 270);
      await tester.pump();
      expect(observed, 1);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      final cropped = contentBottom(tester);
      lateHidden.complete(false);
      await tester.pump();
      expect(contentBottom(tester), closeTo(cropped, 1));
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(observed, greaterThan(1));
      expect(contentBottom(tester), closeTo(cropped, 1));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
    },
    skip: kIsWeb,
  );

  testWidgets(
    'Background stops probes; resume rechecks current native visibility',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await openApp(tester, const Size(390, 844));
      await staleInset(tester);
      final cropped = contentBottom(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      final previousCalls = calls;
      nativeVisible = false;
      await tester.pump(const Duration(seconds: 2));
      expect(calls, previousCalls);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(contentBottom(tester), greaterThan(cropped + 100));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
    },
    skip: kIsWeb,
  );

  testWidgets(
    'Unsupported native visibility stops probes and preserves layout',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await openApp(tester, const Size(390, 844));
      unsupported = true;
      await staleInset(tester);
      final cropped = contentBottom(tester);
      expect(calls, 1);
      await tester.pump(const Duration(seconds: 2));
      expect(calls, 1);
      expect(contentBottom(tester), closeTo(cropped, 1));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
    },
    skip: kIsWeb,
  );

  testWidgets(
    'Non-Android layout never queries or overrides native IME visibility',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await openApp(tester, const Size(390, 844));
      nativeVisible = false;
      await staleInset(tester);
      final cropped = contentBottom(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(calls, 0);
      expect(contentBottom(tester), closeTo(cropped, 1));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
    },
    skip: kIsWeb,
  );
}
