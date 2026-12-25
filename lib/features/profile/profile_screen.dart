import 'package:flutter/services.dart' show AutofillHints;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/backend.dart';
import '../../shared/empty_panel.dart';
import '../sync/account_controller.dart';
import '../sync/workout_sync.dart';
import '../workout/storage/workout_store.dart';
import '../workout/workout_controller.dart';
import 'account_status.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _act(Future<void> Function() action, {String? success}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      await action();
      message = success;
    } on BackendFailure catch (error) {
      message = error.kind == BackendFailureKind.network
          ? 'Nema veze s poslužiteljem. Pokušaj ponovno.'
          : 'Radnja nije uspjela. Provjeri podatke i pokušaj ponovno.';
    } finally {
      if (mounted) {
        setState(() {
          _message = message;
          _busy = false;
        });
      }
    }
  }

  Future<void> _signOut(AccountSource source, WorkoutAccess? access) async {
    final uid = source.currentUid;
    if (access != null && access.uid != null) {
      final draft = ref.read(scopedWorkoutProvider(access).notifier);
      final saved = await draft.flushBeforeSignOut();
      if (!mounted || access.closed) return;
      if (!saved) {
        final leave = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Promjene treninga nisu spremljene'),
            content: const Text(
              'Vrati se u Trening i pokušaj ponovno spremiti promjene ili se '
              'odjavi uz gubitak samo nespremljenih unosa.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Ostani prijavljen'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Ipak se odjavi'),
              ),
            ],
          ),
        );
        if (leave != true || !mounted || access.closed) return;
      }
    }
    await ref.read(accountProvider.notifier).signOut(uid);
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountProvider);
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
    final sync = identical(account.access, liveSync?.access) ? liveSync : null;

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
            autofillHints: const [AutofillHints.password],
            decoration: const InputDecoration(labelText: 'Lozinka'),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => _act(() async {
                        final password = _password.text;
                        _password.clear();
                        await source.signIn(_email.text.trim(), password);
                      }),
                child: const Text('Prijavi se'),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _act(
                        () => source.resetPassword(_email.text.trim()),
                        success: 'Ako račun postoji, upute stižu e-poštom.',
                      ),
                child: const Text('Obnovi lozinku'),
              ),
              if (account.access == null)
                TextButton(
                  onPressed: _busy ? null : controller.useLocalOnly,
                  child: const Text('Nastavi lokalno'),
                ),
            ],
          ),
        ],
        if (account.status == AccountStatus.unverified) ...[
          const SizedBox(height: 12),
          const Text(
            'Otvori poveznicu iz e-pošte i provjeri potvrdu u aplikaciji.',
          ),
          TextButton(
            onPressed: _busy || source == null
                ? null
                : () => _act(
                    source.sendVerification,
                    success: 'Poslana je poveznica za potvrdu adrese.',
                  ),
            child: const Text('Pošalji poveznicu za potvrdu'),
          ),
        ],
        if (sync != null) _SyncDetails(sync: sync),
        if (source != null && source.currentUid != null)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (account.status != AccountStatus.expired)
                TextButton(
                  onPressed: _busy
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
                onPressed: _busy
                    ? null
                    : () => _act(() => _signOut(source, account.access)),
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
          for (final status in WorkoutSyncState.values)
            if (sync.count(status) > 0)
              Text('${workoutSyncLabel(status)} · ${sync.count(status)}'),
        ],
      ),
    ),
  );
}
