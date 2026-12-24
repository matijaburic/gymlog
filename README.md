# GymLog

GymLog is a personal gym workout tracker and progress analytics app for Android
and the web. Phase 1 provides the Croatian app shell, responsive navigation and
theme controls. Phase 2 adds the exercise catalog, multi-select picker and
workout data models. Workout logging, history imports and analytics are future
work. There are no example workouts or prefilled metrics.

See the [project context](docs/PROJECT_CONTEXT.md) for requirements and design
decisions and the [roadmap](docs/ROADMAP.md) for current status and planned work.

## Local setup

Install [Flutter stable](https://docs.flutter.dev/get-started/install) with its
bundled Dart SDK. This project was initialized with Flutter 3.50.4 and Dart 3.14.4.
Use a recent Chrome browser for web development. For Android, install JDK 17,
Android SDK Platform 36, the command-line tools and a device or emulator.
Check the relevant toolchains with `flutter doctor -v`.

From the repository root, run the dependency command and choose a target.

```sh
flutter pub get --enforce-lockfile
flutter run -d chrome
flutter devices
flutter run -d <android-device-id>
```

Open **Profil** and toggle **Tamna tema** to switch between dark and light
mode. Dark is the default. The only persisted preference is the theme, stored
locally when device or browser storage is available.

## Architecture

- `lib/main.dart` loads preferences and starts Riverpod's `ProviderScope`.
- `lib/app/` owns Material 3 themes, GoRouter and the responsive shell. Each
  destination has a URL, including `/#/trening` and `/#/profil` on web.
- `lib/features/` contains one directory per destination. Add domain and data
  layers inside a feature as its use cases emerge.
- `lib/shared/` holds reusable presentation components.
- `lib/core/backend.dart` defines optional session and profile interfaces.
  The defaults perform no network access. A future bootstrap can initialize
  Firebase and override `sessionSourceProvider` with a Firebase Auth adapter and
  `profileSourceProvider` with a Cloud Firestore adapter. The profile provider
  only subscribes when an authenticated user ID is available. Enforce ownership
  with Firestore rules before connecting real data.

No Firebase project, configuration files, keys or paid services are required.
The locally bundled Manrope font is distributed under the
[SIL Open Font License](assets/fonts/OFL.txt).

## Verification

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
```

Widget tests cover Croatian navigation, responsive layouts, larger text,
empty states and theme switching. Provider tests cover signed-out behavior
and user-scoped profile access.

## Build and preview

| Target | Command | Output |
| --- | --- | --- |
| Android APK | `flutter build apk --release` | `build/app/outputs/flutter-apk/app-release.apk` |
| Web/PWA | `flutter build web --release --no-web-resources-cdn` | `build/web/` |

The Android application ID is `com.matijaburic.gymlog`. Version `0.1.0+1` comes
from `pubspec.yaml`. The release-mode APK uses local debug signing for testing.
Production signing is outside this phase.

Serve the web build with `python3 -m http.server 8000 --bind 127.0.0.1 --directory build/web`.
Open [localhost](http://127.0.0.1:8000/) and use the browser's install
option where supported. The manifest supports standalone launch on localhost
or HTTPS. The build bundles CanvasKit locally. Offline startup is outside Phase 1.

## Manual GitHub Actions

**Build Android APK** and **Build Web** run independently on standard Linux
runners using `workflow_dispatch` only. Both cache Flutter and pub dependencies,
verify formatting, analyze, run tests and upload their own build artifact for
seven days. The Android workflow also caches Gradle dependencies.
Neither workflow deploys or publishes releases.
