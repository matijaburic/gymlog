import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The native package manager is authoritative, including build-code
/// overrides; Web uses Flutter's reserved compile-time build metadata
/// rather than fetching a potentially newer deployed version.json.
class AppVersion {
  const AppVersion(this.name, this.buildNumber);

  final String name;
  final String buildNumber;

  String get label => 'Verzija $name+$buildNumber';

  static AppVersion? parse(Object? name, Object? buildNumber) {
    if (name is! String ||
        buildNumber is! String ||
        name.trim().isEmpty ||
        !RegExp(r'^[0-9]+$').hasMatch(buildNumber)) {
      return null;
    }
    return AppVersion(name.trim(), buildNumber);
  }
}

const appInfoChannel = MethodChannel('com.matijaburic.gymlog/app-info');

Future<AppVersion?> loadActualAppVersion() async {
  if (kIsWeb) {
    // Flutter injects these reserved defines from --build-name/--build-number
    // or pubspec on every release build. They describe the running bundle.
    return AppVersion.parse(
      const String.fromEnvironment('FLUTTER_BUILD_NAME'),
      const String.fromEnvironment('FLUTTER_BUILD_NUMBER'),
    );
  }
  if (defaultTargetPlatform != TargetPlatform.android) return null;
  try {
    final actual = await appInfoChannel.invokeMapMethod<String, String>(
      'installedVersion',
    );
    return AppVersion.parse(actual?['versionName'], actual?['versionCode']);
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

final appVersionProvider = FutureProvider<AppVersion?>(
  (ref) => loadActualAppVersion(),
);
