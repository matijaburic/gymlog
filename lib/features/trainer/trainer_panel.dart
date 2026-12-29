import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/backend.dart';
import '../sync/account_controller.dart';
import '../workout/workout_repository.dart';
import '../programs/program_dialog.dart';
import '../workout/workout_controller.dart';
import 'trainer_roster.dart';
import 'coaching_workspace_controls.dart';
import 'coaching_link.dart';
import 'coaching_link_panel.dart';
import '../profile/registration_role.dart';

typedef RosterRequest = ({WorkoutAccess access, bool includeClients});

final trainerRosterProvider = FutureProvider.autoDispose
    .family<TrainerRoster, RosterRequest>((ref, request) async {
      final access = request.access;
      final account = ref.watch(accountProvider);
      final source = ref.read(accountProvider.notifier).source;
      if (account.status != AccountStatus.authorized ||
          !identical(account.access, access) ||
          access.uid == null ||
          source is! TrainerRosterSource) {
        return const TrainerRoster(available: false, trainer: false);
      }
      void check() {
        access.check();
        if (!ref.mounted ||
            !identical(ref.read(personalWorkoutAccessProvider), access) ||
            ref.read(accountProvider).status != AccountStatus.authorized ||
            ref.read(accountTransitionProvider) != null) {
          throw const SyncCancelled();
        }
      }

      check();
      final rosterSource = source as TrainerRosterSource;
      var roster = await rosterSource.readRoster(
        access.uid!,
        check,
        includeClients: request.includeClients,
      );
      check();
      final backend = ref.read(backendBootstrapProvider).backend;
      if (backend == null || !roster.available) return roster;
      final preferences = ref.read(registrationRoleStoreProvider);
      final key = registrationRoleKey(
        backend.environment,
        backend.project,
        access.uid!,
      );
      final pending = await preferences.pending(key);
      check();
      if (pending == RegistrationRole.trainer && !roster.trainer) {
        // The user explicitly selected trainer at registration. This
        // preference only requests the same strict, gated self-role write
        // that the ordinary manual opt-in uses; it is not an access grant.
        await rosterSource.enableTrainer(access.uid!, check);
        check();
        roster = await rosterSource.readRoster(
          access.uid!,
          check,
          includeClients: request.includeClients,
        );
        check();
      }
      if (pending != null &&
          (pending == RegistrationRole.personal || roster.trainer)) {
        await preferences.clear(key);
        check();
      }
      return roster;
    });

/// The entire subtree is scoped to one verified account activation.
/// Roster reads and edits are deliberately online-only until a dedicated,
/// account-isolated client storage and recovery design has been reviewed.
class TrainerPanel extends ConsumerStatefulWidget {
  const TrainerPanel({super.key, required this.access, required this.source});

  final WorkoutAccess access;
  final TrainerRosterSource source;

  @override
  ConsumerState<TrainerPanel> createState() => _TrainerPanelState();
}

class _TrainerPanelState extends ConsumerState<TrainerPanel> {
  final _name = TextEditingController();
  final _contact = TextEditingController();
  final _notes = TextEditingController();
  final _search = TextEditingController();
  bool _expanded = false;
  bool _busy = false;
  bool _showArchived = false;
  String? _editId;
  ClientProfile? _base;
  String? _message;

  RosterRequest get _rosterRequest =>
      (access: widget.access, includeClients: _expanded);

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    _notes.dispose();
    _search.dispose();
    super.dispose();
  }

  void _check() {
    widget.access.check();
    if (!mounted ||
        !identical(ref.read(personalWorkoutAccessProvider), widget.access) ||
        ref.read(accountProvider).status != AccountStatus.authorized ||
        ref.read(accountTransitionProvider) != null) {
      throw const SyncCancelled();
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      _check();
      await action();
      _check();
    } on SyncCancelled {
      return;
    } on BackendFailure catch (error) {
      if (mounted &&
          !widget.access.closed &&
          (error.kind == BackendFailureKind.access ||
              error.kind == BackendFailureKind.session)) {
        _clear();
        ref.invalidate(trainerRosterProvider(_rosterRequest));
      }
      message = error.kind == BackendFailureKind.network
          ? 'Nema veze s poslužiteljem. Zapis nije potvrđen. Pokušaj ponovno.'
          : 'Pristup nije dostupan. Provjeri račun i pokušaj ponovno.';
    } on CoachingDraftPending {
      message = 'Promjene treninga nisu spremljene. Vrati se u Trening i pokušaj ponovno.';
    } on FormatException {
      message = 'Provjeri unesene podatke i pokušaj ponovno.';
    } catch (_) {
      message = 'Radnja nije potvrđena. Pokušaj ponovno.';
    } finally {
      if (mounted && !widget.access.closed) {
        setState(() {
          _busy = false;
          _message ??= message;
        });
      }
    }
  }

  void _start(ClientProfile? profile) {
    setState(() {
      _base = profile;
      _editId = profile?.id ?? newWorkoutId();
      _name.text = profile?.name ?? '';
      _contact.text = profile?.contact ?? '';
      _notes.text = profile?.notes ?? '';
      _message = null;
    });
  }

  void _clear() {
    _editId = null;
    _base = null;
    _name.clear();
    _contact.clear();
    _notes.clear();
  }

  String? _optional(TextEditingController field) {
    final text = ClientProfile.canonicalizeText(field.text);
    return text.isEmpty ? null : text;
  }

  Future<void> _save(ClientProfile? base, ClientProfile proposed) =>
      _act(() async {
        final saved = await widget.source.saveClient(
          widget.access.uid!,
          base,
          proposed,
          _check,
        );
        _check();
        if (!saved) {
          setState(() {
            _message =
                'Zapis je u međuvremenu izmijenjen. '
                'Odustani i otvori aktualni zapis.';
          });
          ref.invalidate(trainerRosterProvider(_rosterRequest));
          return;
        }
        setState(() {
          _clear();
          _message = 'Spremljeno.';
        });
        ref.invalidate(trainerRosterProvider(_rosterRequest));
      });

  @override
  Widget build(BuildContext context) {
    // All privileged content disappears on an account change, not just
    // when an outstanding request finishes.
    final account = ref.watch(accountProvider);
    if (account.status != AccountStatus.authorized ||
        widget.access.closed ||
        ref.watch(accountTransitionProvider) != null ||
        !identical(account.access, widget.access)) {
      return const SizedBox.shrink();
    }
    final result = ref.watch(trainerRosterProvider(_rosterRequest));
    if (result.isLoading) return const SizedBox.shrink();
    if (result.hasError) {
      return TextButton(
        onPressed: () => ref.invalidate(trainerRosterProvider(_rosterRequest)),
        child: const Text('Ponovno provjeri pristup klijentima'),
      );
    }
    final roster = result.asData?.value;
    if (roster == null || !roster.available) return const SizedBox.shrink();
    if (!roster.trainer) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _act(() async {
                      await widget.source.enableTrainer(
                        widget.access.uid!,
                        _check,
                      );
                      _check();
                      ref.invalidate(
                        trainerRosterProvider((
                          access: widget.access,
                          includeClients: false,
                        )),
                      );
                      setState(() => _expanded = true);
                      ref.invalidate(trainerRosterProvider(_rosterRequest));
                    }),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Registriraj se kao trener'),
            ),
            if (_message case final message?)
              Semantics(liveRegion: true, child: Text(message)),
          ],
        ),
      );
    }
    final search = _search.text.trim().toLowerCase();
    final clients = roster.clients.where(
      (profile) =>
          (_showArchived ? profile.archived : !profile.archived) &&
          profile.name.toLowerCase().contains(search),
    );
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextButton.icon(
              onPressed: _busy || _editId != null
                  ? null
                  : () => setState(() => _expanded = !_expanded),
              icon: Icon(_expanded ? Icons.expand_less : Icons.groups_outlined),
              label: const Text('Klijenti'),
            ),
            if (identical(ref.watch(workoutAccessProvider), widget.access))
              TextButton.icon(
                onPressed: _busy || _editId != null
                    ? null
                    : () => showTrainingPrograms(
                        context,
                        widget.access,
                        canStart: false,
                      ),
                icon: const Icon(Icons.calendar_today),
                label: const Text('Moji programi'),
              ),
            if (_expanded) ...[
              const Text(
                'Tvoji klijenti',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const Text('Klijent ne mora imati korisnički račun.'),
              if (_editId == null)
                TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () => ref.invalidate(
                          trainerRosterProvider(_rosterRequest),
                        ),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Osvježi klijente'),
                ),
              const SizedBox(height: 8),
              if (_editId != null) ...[
                Text(_base == null ? 'Novi klijent' : 'Uredi klijenta'),
                TextField(
                  controller: _name,
                  enabled: !_busy,
                  maxLength: 120,
                  decoration: const InputDecoration(labelText: 'Ime klijenta'),
                ),
                TextField(
                  controller: _contact,
                  enabled: !_busy,
                  maxLength: 200,
                  decoration: const InputDecoration(
                    labelText: 'Kontakt (neobavezno)',
                  ),
                ),
                TextField(
                  controller: _notes,
                  enabled: !_busy,
                  maxLength: 2000,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Bilješke (neobavezno)',
                  ),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: _busy
                          ? null
                          : () {
                              try {
                                final profile = ClientProfile(
                                  id: _editId!,
                                  name: ClientProfile.canonicalizeText(
                                    _name.text,
                                  ),
                                  contact: _optional(_contact),
                                  notes: _optional(_notes),
                                  archived: _base?.archived ?? false,
                                  revision: _base == null
                                      ? 0
                                      : _base!.revision + 1,
                                );
                                _save(_base, profile);
                              } on FormatException {
                                setState(
                                  () =>
                                      _message = 'Unesi valjano ime klijenta.',
                                );
                              }
                            },
                      child: const Text('Spremi klijenta'),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _clear();
                              _message = null;
                            }),
                      child: const Text('Odustani'),
                    ),
                  ],
                ),
              ] else ...[
                FilledButton.icon(
                  onPressed: _busy ? null : () => _start(null),
                  icon: const Icon(Icons.add),
                  label: const Text('Dodaj klijenta'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Pronađi klijenta',
                  ),
                ),
                SwitchListTile(
                  title: const Text('Arhivirani klijenti'),
                  contentPadding: EdgeInsets.zero,
                  value: _showArchived,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _showArchived = value),
                ),
                if (clients.isEmpty) const Text('Nema klijenata za prikaz.'),
                for (final profile in clients) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(profile.name),
                    subtitle: const Text('Profil klijenta'),
                    onTap: _busy ? null : () => _start(profile),
                    trailing: Wrap(
                      spacing: 2,
                      children: [
                        if (!profile.archived && roster.coachingAvailable)
                          IconButton(
                            tooltip: 'Otvori treninge klijenta',
                            icon: const Icon(Icons.fitness_center_rounded),
                            onPressed: _busy
                                ? null
                                : () => _act(() async {
                                    await changeCoachingWorkspace(
                                      ref,
                                      clientId: profile.id,
                                    );
                                    if (context.mounted) context.go('/trening');
                                  }),
                          ),
                        IconButton(
                          tooltip: profile.archived
                              ? 'Vrati klijenta'
                              : 'Arhiviraj klijenta',
                          icon: Icon(
                            profile.archived
                                ? Icons.unarchive_outlined
                                : Icons.archive_outlined,
                          ),
                          onPressed:
                              _busy ||
                                  ref
                                          .watch(coachingWorkspaceProvider)
                                          ?.subject
                                          .clientId ==
                                      profile.id
                              ? null
                              : () => _save(
                                  profile,
                                  ClientProfile(
                                    id: profile.id,
                                    name: profile.name,
                                    contact: profile.contact,
                                    notes: profile.notes,
                                    archived: !profile.archived,
                                    revision: profile.revision + 1,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                  if (!profile.archived &&
                      roster.coachingAvailable &&
                      widget.source is CoachingLinkSource &&
                      ref
                              .watch(
                                coachingLinkCapabilityProvider(widget.access),
                              )
                              .asData
                              ?.value ==
                          true)
                    TrainerInvitationControl(
                      key: ValueKey(profile.id),
                      access: widget.access,
                      client: profile,
                      source: widget.source as CoachingLinkSource,
                      disabled: _busy,
                    ),
                ],
              ],
              if (_message case final message?)
                Semantics(liveRegion: true, child: Text(message)),
            ],
          ],
        ),
      ),
    );
  }
}
