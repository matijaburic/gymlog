import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/gym_log.dart';
import 'app/theme.dart';
import 'core/backend.dart';
import 'features/sync/account_controller.dart';
import 'features/sync/firebase_backend.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(['Manrope'], license);
  });
  final preferences = await loadThemePreferences();
  final backend = await bootstrapBackend();
  runApp(
    ProviderScope(
      overrides: [
        preferencesProvider.overrideWithValue(preferences),
        backendBootstrapProvider.overrideWithValue(backend),
        sessionSourceProvider.overrideWithValue(backend.backend?.accounts),
      ],
      child: const GymLog(),
    ),
  );
}
