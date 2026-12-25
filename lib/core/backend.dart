import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Implement with Firebase Authentication when a project is configured.
abstract interface class SessionSource {
  Stream<String?> watchUserId();
}

/// An adapter can map a signed-in user's Firestore document to this value.
abstract interface class ProfileSource {
  Stream<String?> watchDisplayName(String userId);
}

final sessionSourceProvider = Provider<SessionSource?>((ref) => null);
final profileSourceProvider = Provider<ProfileSource?>((ref) => null);

/// Never subscribe to profile data without a current session.
final userIdProvider = StreamProvider<String?>(
  (ref) =>
      ref.watch(sessionSourceProvider)?.watchUserId() ?? Stream.value(null),
);

final displayNameProvider = StreamProvider.autoDispose<String?>((ref) {
  final userId = ref.watch(userIdProvider).asData?.value;
  if (userId == null) return Stream.value(null);
  return ref.watch(profileSourceProvider)?.watchDisplayName(userId) ??
      Stream.value(null);
});

typedef AccountIdentity = ({String uid, String? email, bool verified});

enum BackendFailureKind { network, access, session, other }

class BackendFailure implements Exception {
  const BackendFailure(this.kind);

  final BackendFailureKind kind;
}

abstract interface class AccountSource implements SessionSource {
  Stream<AccountIdentity?> watchIdentity();
  String? get currentUid;
  Future<AccountIdentity> refreshIdentity(String uid);
  Future<bool> fetchAdmission(String uid);
  Future<void> signIn(String email, String password);
  Future<void> signOut();
  Future<void> resetPassword(String email);
  Future<void> sendVerification();
}
