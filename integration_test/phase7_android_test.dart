import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/phase7_cross_platform.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'real Android SQLite and Firebase adapter cross-platform acceptance',
    (tester) async {
      await crossPlatformAcceptance();
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
