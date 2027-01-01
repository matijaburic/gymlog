import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/backend.dart';
import '../../shared/empty_panel.dart';
import '../sync/account_controller.dart';
import '../sync/workout_sync.dart';
import '../trainer/trainer_panel.dart';
import '../trainer/coaching_link.dart';
import '../trainer/coaching_link_panel.dart';
import '../programs/linked_workout_editor.dart';
import '../trainer/trainer_roster.dart';
import '../workout/storage/workout_store.dart';
import '../workout/workout_controller.dart';
import 'account_status.dart';
import 'app_version.dart';
import 'registration_role.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  bool _registration = false;
  RegistrationRole _role = RegistrationRole.personal;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  Future<void> _act(
    Future<void> Function() action, {
    String? success,
    String? Function()? successMessage,
    String? Function(BackendFailure)? failureMessage,
  }) async {
    if (_busy) return;
    final source = ref.read(accountProvider.notifier).source;
    final startingUid = source?.currentUid;
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      await action();
      message =
          successMessage?.call() ??
          (source?.currentUid == startingUid ? success : null);
    } on BackendFailure catch (error) {
      if (source?.currentUid == startingUid) {
        message =
            failureMessage?.call(error) ??
            (error.kind == BackendFailureKind.network
                ? 'Nema veze s poslužiteljem. Pokušaj ponovno.'
                : 'Radnja nije uspjela. Provjeri podatke i pokušaj ponovno.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _message = message;
          _busy = false;
        });
      }
    }
  }

  Future<void> _changeAccount(
    AccountSource source,
    WorkoutAccess? access,
    Future<void> Function(String? uid) change,
  ) async {
    final uid = source.currentUid;
    Future<void> proceed(bool saved) async {
      if (!mounted || source.currentUid != uid) return;
      if (!saved) {
        final discard = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Promjene treninga nisu spremljene'),
            content: const Text(
              'Vrati se u Trening i pokušaj ponovno spremiti promjene '
              'ili nastavi bez nespremljenih unosa.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Odustani'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Odbaci nespremljene unose'),
              ),
            ],
          ),
        );
        if (discard != true || !mounted) return;
      }
      if (source.currentUid != uid ||
          (access?.closed ?? false) ||
          !identical(ref.read(workoutAccessProvider), access)) {
        return;
      }
      await change(uid);
    }

    final workout = access == null
        ? null
        : ref.read(scopedWorkoutProvider(access).notifier);
    await ref
        .read(accountTransitionProvider.notifier)
        .run(access, workout, proceed);
  }

  Future<void> _register(
    AccountSource source,
    AccountRegistrationSource registration,
    WorkoutAccess? access,
  ) async {
    final email = _email.text.trim();
    final password = _password.text;
    final role = _role;
    if (email.isEmpty ||
        !email.contains('@') ||
        password.length < 6 ||
        password != _confirmPassword.text) {
      setState(() {
        _message =
            'Unesi valjanu e-poštu i ponovi lozinku od najmanje 6 znakova.';
      });
      return;
    }
    final backend = ref.read(backendBootstrapProvider).backend;
    if (backend == null) return;
    final preferences = ref.read(registrationRoleStoreProvider);
    RegistrationResult? created;
    await _act(
      () => _changeAccount(source, access, (_) async {
        if (source.currentUid != null) return;
        if (mounted) {
          _password.clear();
          _confirmPassword.clear();
        }
        final result = await registration.createAccount(email, password);
        if (source.currentUid != result.uid) return;
        // Only a successful creation response supplies the new account UID.
        // Never attach a role choice to an arbitrary subsequent identity.
        await preferences.remember(
          registrationRoleKey(backend.environment, backend.project, result.uid),
          role,
        );
        if (source.currentUid != result.uid) return;
        created = result;
        if (mounted) {
          setState(() => _registration = false);
          ref.invalidate(trainerRosterProvider);
        }
      }),
      failureMessage: (error) =>
          error.kind == BackendFailureKind.network ||
              error.kind == BackendFailureKind.session
          ? 'Izrada računa nije potvrđena. Pokušaj prijavu ili obnovu lozinke prije ponovne registracije.'
          : null,
      successMessage: () {
        final result = created;
        if (result == null || source.currentUid != result.uid) return null;
        return result.verificationSent
            ? 'Račun je izrađen. Provjeri poveznicu za potvrdu e-pošte.'
            : 'Račun je izrađen. Pošalji poveznicu za potvrdu iz profila.';
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountProvider);
    ref.listen(accountProvider, (previous, next) {
      // Clear credentials and any unsubmitted role whenever identity changes.
      if (previous?.email != next.email ||
          previous?.access?.uid != next.access?.uid) {
        _email.clear();
        _password.clear();
        _confirmPassword.clear();
        if (mounted) {
          setState(() {
            _registration = false;
            _role = RegistrationRole.personal;
            _message = null;
          });
        }
      }
    });

    final activeAccess = ref.watch(workoutAccessProvider);
    final busy = _busy || ref.watch(accountTransitionProvider) != null;
    final displayName = ref.watch(displayNameProvider).asData?.value;
    final controller = ref.read(accountProvider.notifier);
    final source = controller.source;
    final showSignIn =
        source != null &&
        (account.status == AccountStatus.signedOut ||
            (account.status == AccountStatus.expired &&
                source.currentUid == null));
    final colors = Theme.of(context).colorScheme;
    final liveSync = ref.watch(syncViewProvider).asData?.value;
    final sync = identical(activeAccess, liveSync?.access) ? liveSync : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EmptyPanel(
          icon: Icons.person_outline_rounded,
          title: account.email ?? displayName ?? 'Osobni profil',
          message: accountStatusLabel(account.status),
        ),
        if (account.status == AccountStatus.disabled ||
            account.status == AccountStatus.signedOut) ...[
          const SizedBox(height: 12),
          const Text('Lokalni treninzi dostupni su samo na ovom uređaju.'),
        ],
        if (source != null && showSignIn) ...[
          const SizedBox(height: 16),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(labelText: 'Adresa e-pošte'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _password,
            obscureText: true,
            autofillHints: _registration
                ? const [AutofillHints.newPassword]
                : const [AutofillHints.password],
            decoration: const InputDecoration(labelText: 'Lozinka'),
          ),
          if (_registration && source is AccountRegistrationSource) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _confirmPassword,
              obscureText: true,
              autofillHints: const [AutofillHints.newPassword],
              decoration: const InputDecoration(labelText: 'Ponovi lozinku'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<RegistrationRole>(
              initialValue: _role,
              decoration: const InputDecoration(labelText: 'Vrsta računa'),
              items: const [
                DropdownMenuItem(
                  value: RegistrationRole.personal,
                  child: Text('Osobni račun'),
                ),
                DropdownMenuItem(
                  value: RegistrationRole.trainer,
                  child: Text('Trener'),
                ),
              ],
              onChanged: busy
                  ? null
                  : (value) {
                      if (value != null) setState(() => _role = value);
                    },
            ),
            const SizedBox(height: 8),
            const Text(
              'Potvrdi e-poštu nakon registracije. Pristup zatvorenom pilotu i dalje se odobrava zasebno.',
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: busy
                  ? null
                  : () => _register(
                      source,
                      source as AccountRegistrationSource,
                      activeAccess,
                    ),
              child: const Text('Izradi račun'),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() {
                      _registration = false;
                      _password.clear();
                      _confirmPassword.clear();
                      _message = null;
                    }),
              child: const Text('Već imam račun'),
            ),
          ] else ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: busy
                      ? null
                      : () => _act(() async {
                          if (source.currentUid != null) return;
                          final email = _email.text.trim();
                          final password = _password.text;
                          await _changeAccount(source, activeAccess, (_) {
                            _password.clear();
                            return source.signIn(email, password);
                          });
                        }),
                  child: const Text('Prijavi se'),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => _act(
                          () => source.resetPassword(_email.text.trim()),
                          success: 'Ako račun postoji, upute stižu e-poštom.',
                        ),
                  child: const Text('Obnovi lozinku'),
                ),
                if (source is AccountRegistrationSource)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            _registration = true;
                            _password.clear();
                            _confirmPassword.clear();
                            _role = RegistrationRole.personal;
                            _message = null;
                          }),
                    child: const Text('Registriraj se'),
                  ),
                if (account.access == null)
                  TextButton(
                    onPressed: busy ? null : controller.useLocalOnly,
                    child: const Text('Nastavi lokalno'),
                  ),
              ],
            ),
          ],
        ],
        if (account.status == AccountStatus.unverified) ...[
          const SizedBox(height: 12),
          const Text(
            'Otvori poveznicu iz e-pošte i provjeri potvrdu u aplikaciji.',
          ),
          TextButton(
            onPressed: busy || source == null
                ? null
                : () => _act(
                    source.sendVerification,
                    success: 'Poslana je poveznica za potvrdu adrese.',
                  ),
            child: const Text('Pošalji poveznicu za potvrdu'),
          ),
        ],
        if (account.status == AccountStatus.authorized &&
            account.access != null &&
            source is TrainerRosterSource)
          TrainerPanel(
            key: ObjectKey(account.access),
            access: account.access!,
            source: source as TrainerRosterSource,
          ),
        if (account.status == AccountStatus.authorized &&
            account.access != null &&
            source is CoachingLinkSource)
          CoachingLinkPanel(
            key: ValueKey(('coaching-link', account.access)),
            access: account.access!,
            source: source as CoachingLinkSource,
          ),
        if (account.access != null &&
            [
              AccountStatus.authorized,
              AccountStatus.offline,
            ].contains(account.status) &&
            identical(activeAccess, account.access))
          LinkedRecoveryPanel(
            key: ValueKey(('linked-recovery', account.access)),
            access: account.access!,
          ),
        if (sync != null) _SyncDetails(sync: sync),
        if (source != null && source.currentUid != null)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (account.status != AccountStatus.expired)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => _act(() async {
                          final currentSync = ref.read(workoutSyncProvider);
                          await controller.refresh(deliberate: true);
                          await currentSync?.request(
                            reconcile: true,
                            deliberate: true,
                          );
                        }),
                  child: Text(
                    account.status == AccountStatus.unverified
                        ? 'Provjeri potvrdu'
                        : 'Pokušaj ponovno',
                  ),
                ),
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => _act(
                        () => _changeAccount(
                          source,
                          activeAccess,
                          controller.signOut,
                        ),
                      ),
                child: const Text('Odjavi se'),
              ),
            ],
          ),
        if (_message case final message?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(liveRegion: true, child: Text(message)),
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
        const SizedBox(height: 16),
        if (ref.watch(appVersionProvider).asData?.value case final actual?)
          Text(
            actual.label,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
      ],
    );
  }
}

class _SyncDetails extends StatelessWidget {
  const _SyncDetails({required this.sync});

  final SyncView sync;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (sync.running) const Text('Sinkronizacija u tijeku'),
          if (sync.failure == BackendFailureKind.network)
            const Text('Nema veze s poslužiteljem.')
          else if (sync.failure != null)
            const Text('Sinkronizacija nije uspjela.'),
          if (recoveryLabel(sync.recovery) case final label?) Text(label),
          if (sync.deferredFractional.isNotEmpty)
            const Text(fractionalSyncWaitingLabel),
          if (sync.deferredAdvanced.isNotEmpty)
            const Text(advancedSyncWaitingLabel),
          for (final status in WorkoutSyncState.values)
            if (sync.count(status) > 0)
              Text('${workoutSyncLabel(status)} · ${sync.count(status)}'),
        ],
      ),
    ),
  );
}
