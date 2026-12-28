import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/sync/account_controller.dart';
import '../features/trainer/coaching_workspace_controls.dart';
import 'destination.dart';
import 'theme.dart';

class GymShell extends StatelessWidget {
  const GymShell({super.key, required this.current, required this.child});

  final Destination current;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 820;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1112),
            child: SingleChildScrollView(
              key: ValueKey(current),
              padding: EdgeInsets.fromLTRB(
                wide ? 36 : 20,
                wide ? 32 : 14,
                wide ? 36 : 20,
                32,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Header(),
                  SizedBox(height: wide ? 48 : 28),
                  Semantics(
                    header: true,
                    child: Text(
                      current == Destination.home ? 'Danas' : current.label,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: wide ? 44 : 34,
                        height: 1.15,
                        letterSpacing: -1.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const _LocalFallbackNotice(),
                  const CoachingRetirementNotice(),
                  const CoachingWorkspaceBanner(),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.outlineVariant)),
        ),
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: NavigationBar(
              selectedIndex: current.index,
              onDestinationSelected: (index) =>
                  context.go(Destination.values[index].path),
              destinations: [
                for (final item in Destination.values)
                  NavigationDestination(
                    icon: Icon(item.icon),
                    selectedIcon: Icon(item.selectedIcon),
                    label: item.label,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final dark = ref.watch(themeProvider) == ThemeMode.dark;
    return Row(
      children: [
        Transform(
          transform: Matrix4.skewX(-.31),
          alignment: Alignment.center,
          child: Row(
            children: [
              for (final height in [11.0, 19.0, 27.0])
                Container(
                  width: 7,
                  height: height,
                  margin: const EdgeInsets.only(right: 3),
                  color: colors.primary,
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: Text(
            'GymLog',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -1,
            ),
          ),
        ),
        IconButton.filledTonal(
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          style: IconButton.styleFrom(
            backgroundColor: colors.surfaceContainer,
            foregroundColor: colors.onSurface,
          ),
          tooltip: dark ? 'Uključi svijetlu temu' : 'Uključi tamnu temu',
          icon: Icon(
            dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          ),
          onPressed: () => ref.read(themeProvider.notifier).setDark(!dark),
        ),
      ],
    );
  }
}

// Keep the fallback visible on all routes, including history and analytics.
// A local-only list is not a recovered or complete account history.
class _LocalFallbackNotice extends ConsumerWidget {
  const _LocalFallbackNotice();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(accountProvider.select((value) => value.status));
    if (status != AccountStatus.configurationError) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        liveRegion: true,
        child: const Text(
          'Sinkronizacija nije dostupna. Prikazuju se samo lokalni treninzi. '
          'Novi treninzi ostaju na ovom uređaju.',
        ),
      ),
    );
  }
}
