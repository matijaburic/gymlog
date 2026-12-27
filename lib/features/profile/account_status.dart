import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/destination.dart';
import '../../shared/empty_panel.dart';
import '../sync/account_controller.dart';
import '../sync/workout_sync.dart';
import '../workout/storage/workout_store.dart';

String accountStatusLabel(AccountStatus status) => switch (status) {
  AccountStatus.disabled || AccountStatus.signedOut => 'Samo na ovom uređaju',
  AccountStatus.configurationError => 'Sinkronizacija nije konfigurirana',
  AccountStatus.initializing => 'Provjera prijave',
  AccountStatus.unverified => 'Potvrdi adresu e-pošte',
  AccountStatus.notAdmitted => 'Račun nema pristup pilot-programu',
  AccountStatus.authorized => 'Račun je povezan',
  AccountStatus.offline => 'Nema veze s poslužiteljem',
  AccountStatus.expired => 'Potreban je ponovni pristup računu',
  AccountStatus.permissionDenied => 'Pristup sinkronizaciji je odbijen',
  AccountStatus.unavailable => 'Pristup računu trenutačno nije dostupan',
};

String workoutSyncLabel(WorkoutSyncState state) => switch (state) {
  WorkoutSyncState.local => 'Samo na ovom uređaju',
  WorkoutSyncState.pending => 'Čeka sinkronizaciju',
  WorkoutSyncState.confirmed => 'Sinkronizirano',
  WorkoutSyncState.rejected => 'Sinkronizacija nije uspjela',
  WorkoutSyncState.conflict => 'Sukob zapisa treninga',
  WorkoutSyncState.deletionPending => 'Čeka brisanje u oblaku',
  WorkoutSyncState.deleted => 'Obrisano',
  WorkoutSyncState.editPending => 'Izmjene čekaju sinkronizaciju',
  WorkoutSyncState.editConflict => 'Sukob izmjena treninga',
  WorkoutSyncState.deletedQuarantined =>
    'Obrisano – sporni lokalni zapis sačuvan',
};

const fractionalSyncWaitingLabel =
    'Treninzi s decimalnim ponavljanjima spremljeni su na ovom uređaju. '
    'Čekaju omogućavanje sinkronizacije za novije verzije.';

const advancedSyncWaitingLabel =
    'Treninzi s novim mjerenjima spremljeni su na ovom uređaju. '
    'Čekaju omogućavanje sinkronizacije za novije verzije.';

String? recoveryLabel(RecoveryStatus status) => switch (status) {
  RecoveryStatus.waiting => 'Čeka obnovu povijesti treninga',
  RecoveryStatus.restoring => 'Obnavljanje povijesti treninga',
  RecoveryStatus.restored => 'Povijest treninga je obnovljena',
  RecoveryStatus.incomplete => 'Obnova povijesti treninga nije dovršena',
};

class WorkoutAccountGate extends StatelessWidget {
  const WorkoutAccountGate({super.key, required this.status});

  final AccountStatus status;

  @override
  Widget build(BuildContext context) {
    if (status == AccountStatus.initializing) {
      return const Center(
        child: CircularProgressIndicator(semanticsLabel: 'Provjera prijave'),
      );
    }
    return Column(
      children: [
        EmptyPanel(
          icon: Icons.lock_outline,
          title: accountStatusLabel(status),
          message: status == AccountStatus.signedOut
              ? 'U profilu odaberi račun ili nastavi s lokalnim treninzima.'
              : 'U profilu provjeri pristup treninzima.',
        ),
        TextButton(
          onPressed: () => context.go(Destination.profile.path),
          child: const Text('Otvori profil'),
        ),
      ],
    );
  }
}
