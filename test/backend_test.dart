import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/core/backend.dart';

class _Session implements SessionSource {
  @override
  Stream<String?> watchUserId() => Stream.value('test-id');
}

class _Profiles implements ProfileSource {
  final reads = <String>[];

  @override
  Stream<String?> watchDisplayName(String userId) {
    reads.add(userId);
    return Stream.value(null);
  }
}

void main() {
  test('No profile access without a signed-in user', () async {
    final profiles = _Profiles();
    final container = ProviderContainer.test(
      overrides: [profileSourceProvider.overrideWithValue(profiles)],
    );
    expect(
      await container.listen(userIdProvider.future, (_, _) {}).read(),
      isNull,
    );
    expect(
      await container.listen(displayNameProvider.future, (_, _) {}).read(),
      isNull,
    );
    expect(profiles.reads, isEmpty);
  });

  test('Profile adapter is scoped to the current user', () async {
    final profiles = _Profiles();
    final container = ProviderContainer.test(
      overrides: [
        sessionSourceProvider.overrideWithValue(_Session()),
        profileSourceProvider.overrideWithValue(profiles),
      ],
    );
    await container.listen(userIdProvider.future, (_, _) {}).read();
    await container.listen(displayNameProvider.future, (_, _) {}).read();
    expect(profiles.reads, ['test-id']);
  });
}
