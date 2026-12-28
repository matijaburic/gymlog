import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../sync/account_controller.dart';

enum RegistrationRole { personal, trainer }

typedef RegistrationResult = ({String uid, bool verificationSent});

/// Account creation is a separate capability; current account and workout
/// authorization still come only from the ordinary verified admission flow.
abstract interface class AccountRegistrationSource {
  Future<RegistrationResult> createAccount(String email, String password);
}

/// A local preference, never an authorization credential. Keyed by exact
/// environment/project/returned Firebase UID, not email or device alone.
abstract interface class RegistrationRoleStore {
  Future<void> remember(String scope, RegistrationRole role);
  Future<RegistrationRole?> pending(String scope);
  Future<void> clear(String scope);
}

String registrationRoleKey(String environment, String project, String uid) =>
    'registration-role-v1:${accountStorageKey(environment, project, uid)}';

class SharedRegistrationRoleStore implements RegistrationRoleStore {
  final SharedPreferencesAsync _preferences = SharedPreferencesAsync();

  @override
  Future<void> remember(String scope, RegistrationRole role) async {
    try {
      await _preferences.setString(scope, role.name);
    } on Exception {
      // If storage is unavailable, the user can still opt into trainer
      // mode later from their admitted account; never infer authorization.
    }
  }

  @override
  Future<RegistrationRole?> pending(String scope) async {
    try {
      final value = await _preferences.getString(scope);
      return RegistrationRole.values
          .where((role) => role.name == value)
          .firstOrNull;
    } on Exception {
      return null;
    }
  }

  @override
  Future<void> clear(String scope) async {
    try {
      await _preferences.remove(scope);
    } on Exception {
      // An identical role creation is idempotent on a later retry.
    }
  }
}

final registrationRoleStoreProvider = Provider<RegistrationRoleStore>(
  (ref) => SharedRegistrationRoleStore(),
);
