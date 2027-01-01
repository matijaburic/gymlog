import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/history/history_screen.dart';
import '../features/home/home_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/progress/progress_screen.dart';
import '../features/workout/workout_screen.dart';
import 'destination.dart';
import 'shell.dart';

final routerProvider = Provider<GoRouter>((ref) {
  // Native Android has no browser history. Keep a history of paths, not
  // mounted screens: previous editors must not retain old account state.
  final history = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? _AndroidDestinationHistory()
      : null;
  late final GoRouter router;
  router = GoRouter(
    onException: (context, state, router) => router.go(Destination.home.path),
    routes: [
      for (final item in Destination.values)
        GoRoute(
          path: item.path,
          pageBuilder: (context, state) {
            final shell = GymShell(
              current: item,
              child: switch (item) {
                Destination.home => const HomeScreen(),
                Destination.workout => const WorkoutScreen(),
                Destination.progress => const ProgressScreen(),
                Destination.history => const HistoryScreen(),
                Destination.profile => const ProfileScreen(),
              },
            );
            return NoTransitionPage(
              key: state.pageKey,
              child: history == null
                  ? shell
                  : PopScope<Object?>(
                      canPop: !history.hasPrevious(item.path),
                      onPopInvokedWithResult: (didPop, _) {
                        if (didPop) return;
                        final previous = history.backFrom(item.path);
                        if (previous != null) router.go(previous);
                      },
                      child: shell,
                    ),
            );
          },
        ),
    ],
  );
  if (history != null) {
    void recordDestination() {
      history.visit(router.routerDelegate.currentConfiguration.uri.path);
    }

    router.routerDelegate.addListener(recordDestination);
    recordDestination();
    ref.onDispose(
      () => router.routerDelegate.removeListener(recordDestination),
    );
  }
  ref.onDispose(router.dispose);
  return router;
});

class _AndroidDestinationHistory {
  final _previous = <String>[];
  String? _current;

  void visit(String path) {
    if (!Destination.values.any((item) => item.path == path)) return;
    if (_current == path) return;
    if (_current case final current?) {
      _previous.add(current);
    }
    _current = path;
  }

  bool hasPrevious(String path) => _current == path && _previous.isNotEmpty;

  String? backFrom(String path) {
    if (!hasPrevious(path)) return null;
    // Record the target now so the delegate's subsequent notification will
    // not add the route we just left back into the stack.
    return _current = _previous.removeLast();
  }
}
