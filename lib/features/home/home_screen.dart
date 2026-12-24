import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/destination.dart';
import '../../app/theme.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final cards = [
          _Shortcut(
            destination: Destination.progress,
            color: colors.primary,
            description: 'Prati promjene kroz vrijeme.',
          ),
          _Shortcut(
            destination: Destination.history,
            color: colors.secondary,
            description: 'Pregledaj prošle treninge.',
          ),
        ];
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Expanded(flex: 3, child: _WorkoutBanner()),
              const SizedBox(width: 20),
              Expanded(
                flex: 2,
                child: Column(
                  children: [
                    cards.first,
                    const SizedBox(height: 16),
                    cards.last,
                  ],
                ),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _WorkoutBanner(),
            const SizedBox(height: 28),
            const Text(
              'Pregled',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                letterSpacing: -.5,
              ),
            ),
            const SizedBox(height: 14),
            cards.first,
            const SizedBox(height: 12),
            cards.last,
          ],
        );
      },
    );
  }
}

class _WorkoutBanner extends StatelessWidget {
  const _WorkoutBanner();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final large = width > 450;
        final hideIllustration =
            MediaQuery.textScalerOf(context).scale(30) > 37 || width < 270;
        return ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFDEFF91), lime, Color(0xFF9CDA33)],
              ),
            ),
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Positioned(
                  right: -width * .22,
                  child: Transform.rotate(
                    angle: .46,
                    child: Row(
                      children: [
                        for (int i = 0; i < 5; i++)
                          Container(
                            width: width * .085,
                            height: width * 1.6,
                            margin: EdgeInsets.only(right: width * .035),
                            color: const Color(0x28FFFFFF),
                          ),
                      ],
                    ),
                  ),
                ),
                if (!hideIllustration)
                  Positioned(
                    right: -width * .035,
                    top: 0,
                    bottom: width < 330 ? 54 : 0,
                    child: Image.asset(
                      'assets/images/dumbbell.webp',
                      width: width * (width < 330 ? .51 : .57),
                      excludeFromSemantics: true,
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.all(large ? 32 : 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.bolt_rounded, color: ink, size: 30),
                      const SizedBox(height: 14),
                      Text(
                        'Vrijeme za\ntrening',
                        style: TextStyle(
                          fontSize: (width * .083).clamp(25, 46),
                          fontWeight: FontWeight.w800,
                          height: 1.06,
                          letterSpacing: -1,
                          color: ink,
                        ),
                      ),
                      SizedBox(height: large ? 36 : 26),
                      FilledButton.icon(
                        onPressed: () => context.go(Destination.workout.path),
                        style: FilledButton.styleFrom(
                          backgroundColor: ink,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 14,
                          ),
                          minimumSize: const Size(0, 50),
                        ),
                        iconAlignment: IconAlignment.end,
                        icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                        label: const Text(
                          'Otvori trening',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({
    required this.destination,
    required this.color,
    required this.description,
  });

  final Destination destination;
  final Color color;
  final String description;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go(destination.path),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: MediaQuery.sizeOf(context).width >= 820 ? 44 : 20,
          ),
          child: Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(16),
                ),
                width: 50,
                height: 50,
                child: Icon(destination.icon, color: color, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      destination.label,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
