import 'package:gymlog/features/profile/registration_role.dart';

class MemoryRegistrationRoleStore implements RegistrationRoleStore {
  final values = <String, RegistrationRole>{};
  @override
  Future<void> remember(String scope, RegistrationRole role) async {
    values[scope] = role;
  }

  @override
  Future<RegistrationRole?> pending(String scope) async => values[scope];
  @override
  Future<void> clear(String scope) async {
    values.remove(scope);
  }
}
