import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/backend.dart';
import '../../shared/empty_panel.dart';
import '../../app/theme.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final displayName = ref.watch(displayNameProvider).asData?.value;
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EmptyPanel(
          icon: Icons.person_outline_rounded,
          title: displayName ?? 'Osobni profil',
          message: displayName == null
              ? 'Prijava i sinkronizacija još nisu dostupne.'
              : 'Tvoj GymLog račun',
        ),
        const SizedBox(height: 16),
        Material(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(22),
          clipBehavior: Clip.antiAlias,
          child: SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(
              vertical: 10,
              horizontal: 20,
            ),
            title: const Text(
              'Tamna tema',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            value: ref.watch(themeProvider) == ThemeMode.dark,
            onChanged: ref.read(themeProvider.notifier).setDark,
          ),
        ),
      ],
    );
  }
}
