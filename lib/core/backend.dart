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
