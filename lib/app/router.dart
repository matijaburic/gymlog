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
  final router = GoRouter(
    onException: (context, state, router) => router.go(Destination.home.path),
    routes: [
      for (final item in Destination.values)
        GoRoute(
          path: item.path,
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: GymShell(
              current: item,
              child: switch (item) {
                Destination.home => const HomeScreen(),
                Destination.workout => const WorkoutScreen(),
                Destination.progress => const ProgressScreen(),
                Destination.history => const HistoryScreen(),
                Destination.profile => const ProfileScreen(),
              },
            ),
          ),
        ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
