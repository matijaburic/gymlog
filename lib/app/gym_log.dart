import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/sync/account_controller.dart';
import '../features/sync/workout_sync.dart';
import '../features/workout/workout_controller.dart';
import 'android_ime_viewport_guard.dart';
import 'router.dart';
import 'theme.dart';

final _syncLifecycleProvider = Provider<void>((ref) {
  final sync = ref.watch(workoutSyncProvider);
  final account = ref.read(accountProvider.notifier);
  final lifecycle = AppLifecycleListener(
    onStateChange: (state) {
      final foreground = state == AppLifecycleState.resumed;
      sync?.setForeground(foreground);
      if (foreground) {
        unawaited(
          account.refresh().then<void>((_) async {
            if (ref.mounted) await sync?.request(reconcile: true);
          }),
        );
      }
    },
  );
  final initial = WidgetsBinding.instance.lifecycleState;
  if (initial != null) {
    sync?.setForeground(initial == AppLifecycleState.resumed);
  }
  ref.onDispose(lifecycle.dispose);
});

class GymLog extends ConsumerWidget {
  const GymLog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    ref.watch(_syncLifecycleProvider);
    ref.listen(workoutAccessProvider, (previous, current) {
      if (previous == null || identical(previous, current)) return;
      // Retired coaching controllers self-dispose only after accepted
      // local draft inputs have been durably drained. Old UI is hidden by
      // the activation key immediately; no remote work survives closure.
      if (previous.coaching == null) {
        ref.invalidate(scopedWorkoutProvider(previous));
      }
      router.routerDelegate.navigatorKey.currentState?.popUntil(
        (route) => route is! PopupRoute,
      );
    });
    return MaterialApp.router(
      title: 'GymLog',
      debugShowCheckedModeBanner: false,
      locale: const Locale('hr'),
      supportedLocales: const [Locale('hr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: gymTheme(Brightness.light),
      darkTheme: gymTheme(Brightness.dark),
      themeMode: ref.watch(themeProvider),
      routerConfig: router,
      builder: (context, child) =>
          AndroidImeViewportGuard(child: child ?? const SizedBox.shrink()),
    );
  }
}
