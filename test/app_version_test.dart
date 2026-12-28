import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/app/gym_log.dart';
import 'package:gymlog/features/profile/app_version.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_controller.dart';

import 'support/memory_workout_store.dart';
import 'widget_test.dart' show tapVisible;

void main() {
  test('version label includes actual build and rejects missing metadata', () {
    expect(AppVersion.parse('0.3.0', '14')?.label, 'Verzija 0.3.0+14');
    expect(AppVersion.parse('0.3.0', '15')?.label, 'Verzija 0.3.0+15');
    expect(AppVersion.parse('0.3.0', ''), isNull);
    expect(AppVersion.parse(null, '14'), isNull);
    expect(AppVersion.parse('0.3.0', 'unknown'), isNull);
  });
  testWidgets('Android reads package-manager metadata through native channel', (
    tester,
  ) async {
    if (kIsWeb) return;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(appInfoChannel, (call) async {
      expect(call.method, 'installedVersion');
      return {'versionName': '0.3.0', 'versionCode': '42'};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(appInfoChannel, null));
    expect((await loadActualAppVersion())?.label, 'Verzija 0.3.0+42');
    messenger.setMockMethodCallHandler(
      appInfoChannel,
      (_) async => throw PlatformException(code: 'installed_version'),
    );
    expect(await loadActualAppVersion(), isNull);
  });
  testWidgets('Profile shows actual build even without account or Firebase', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutRepositoryProvider.overrideWithValue(
            LocalWorkoutRepository(store: MemoryWorkoutStore()),
          ),
          appVersionProvider.overrideWith(
            (ref) async => const AppVersion('0.3.0', '42'),
          ),
        ],
        child: const GymLog(),
      ),
    );
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Profil'));
    expect(find.text('Verzija 0.3.0+42'), findsOneWidget);
  });
}
