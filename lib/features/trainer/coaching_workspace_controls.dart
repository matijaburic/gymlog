import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../sync/account_controller.dart';
import '../workout/workout_controller.dart';

/// Scope changes share the existing write-drain barrier. An unsaved draft
/// never gets discarded just because a trainer selects a different client.
Future<void> changeCoachingWorkspace(WidgetRef ref, {String? clientId}) async {
  final expected = ref.read(workoutAccessProvider);
  final workout = expected == null
      ? null
      : ref.read(scopedWorkoutProvider(expected).notifier);
  var changed = false;
  await ref.read(accountTransitionProvider.notifier).run(expected, workout, (
    saved,
  ) async {
    if (!saved) throw const CoachingDraftPending();
    final controller = ref.read(coachingWorkspaceProvider.notifier);
    if (clientId == null) {
      controller.returnPersonal(expected);
    } else {
      await controller.open(clientId, expected);
    }
    changed = true;
  });
  if (!changed) throw const SyncCancelled();
}

class CoachingWorkspaceBanner extends ConsumerWidget {
  const CoachingWorkspaceBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(coachingWorkspaceProvider);
    if (workspace == null) return const SizedBox.shrink();
    final access = ref.watch(workoutAccessProvider);
    final active = access != null && identical(access, workspace.access);
    final busy = ref.watch(accountTransitionProvider) != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (active) ...[
                Text(
                  'Klijent',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Semantics(
                  header: true,
                  child: Text(
                    workspace.subject.name,
                    key: const ValueKey('active-coaching-client-name'),
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ] else ...[
                const Text(
                  'Klijentski radni prostor nije dostupan',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const Text('Ponovno odaberi klijenta uz vezu s poslužiteljem.'),
              ],
              OutlinedButton.icon(
                key: const ValueKey('coaching-return-personal'),
                onPressed: busy
                    ? null
                    : () async {
                        try {
                          await changeCoachingWorkspace(ref);
                        } on CoachingDraftPending {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Promjene nisu spremljene. Vrati se u Trening i pokušaj ponovno.',
                                ),
                              ),
                            );
                          }
                        } on SyncCancelled {
                          // A newer account/scope transition superseded this.
                        }
                      },
                icon: const Icon(Icons.person_outline),
                label: const Text('Moji treninzi'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Show outstanding retirement saves on every tab for the same actor only,
/// even on personal workouts or another client. Never show subject names.
class CoachingRetirementNotice extends ConsumerWidget {
  const CoachingRetirementNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(personalWorkoutAccessProvider)?.uid;
    final entries = ref
        .watch(retiredCoachingWritesProvider)
        .values
        .where((entry) => uid != null && entry.uid == uid)
        .toList();
    if (entries.isEmpty) return const SizedBox.shrink();
    final failed = entries.any((entry) => entry.failed);
    final busy = ref.watch(accountTransitionProvider) != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                failed
                    ? 'Neki unosi klijentskog treninga nisu spremljeni.'
                    : 'Spremaju se zadnji unosi klijentskog treninga.',
              ),
              const Text('Ne zatvaraj aplikaciju dok spremanje ne završi.'),
              if (failed)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => ref
                            .read(coachingWorkspaceProvider.notifier)
                            .retryRetiredForCurrentAccount(),
                  child: const Text('Pokušaj ponovno spremiti unose'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
