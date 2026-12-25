# GymLog

GymLog is a personal gym workout tracker and progress analytics app for Android
and the web. Phase 1 provides the Croatian app shell, responsive navigation and
theme controls. Phase 2 adds the exercise catalog, multi-select picker and
workout data models. Phase 3 adds local workout logging and completed history.
The app starts with empty workout data.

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
- `lib/features/workout/` owns the injectable local repository and Riverpod
  draft and history state.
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
and user-scoped profile access. Workout tests use synthetic records for draft
restoration, set edits, picker removal, prefill, atomic promotion and stale
revisions. Compact-entry coverage includes clearing a box, retaining gaps in a
restored draft, shared decimal weight and preserving sets that need details.

## Build and preview

| Target | Command | Output |
| --- | --- | --- |
| Android APK | `flutter build apk --release` | `build/app/outputs/flutter-apk/app-release.apk` |
| Web/PWA | `flutter build web --release --no-web-resources-cdn` | `build/web/` |

The Android application ID is `com.matijaburic.gymlog`. Version `0.2.0+2` comes
from `pubspec.yaml`. The default release-mode APK uses debug signing and is
for synthetic-data testing.

Serve the web build with `python3 -m http.server 8000 --bind 127.0.0.1 --directory build/web`.
Open [localhost](http://127.0.0.1:8000/) and use the browser's install
option where supported. The manifest supports standalone launch on localhost
or HTTPS. The build bundles CanvasKit locally. An already-loaded app can log
without a network connection. Offline startup is a separate task.

## Manual GitHub Actions

**Build Android APK** and **Build Web** run independently on standard Linux
runners using `workflow_dispatch` only. Both cache Flutter and pub dependencies,
verify formatting, analyze, run tests and upload their own build artifact for
seven days. The Android workflow also caches Gradle dependencies.
Both workflows produce build artifacts only.

## Local workout data

In **Trening**, start a workout and select exercises. Use the shared **kg**
field and enter repetitions in any of boxes **1** to **4**. Weight is optional
and accepts a decimal comma or point. Each filled box saves one set in box
order. Clearing a box removes that set, and entering zero records zero.
Open the exercise name to enter individual weights, add more sets, or view
preserved measurements such as duration and distance. Finish the workout to
see it in **Povijest**. Logging saves one draft and the
completed history on the current Android installation or browser origin
(scheme, host and port) and profile. Use the same origin when serving a web
upgrade. A browser must support strict IndexedDB transactions and allow site
storage. If access fails, enable storage for the site or try a current browser.

Android workout files are app-private and excluded from OS backup and transfer.
Uninstalling or clearing app data removes them. Browser site-data clearing,
private-session expiry and storage eviction can remove IndexedDB data. A sudden
app termination can interrupt a pending edit. Reopen to resume the last
committed version. If saving fails while the app remains open, use the retry
action. A stale browser tab must reload before editing again.
[Browser storage and eviction](https://developer.mozilla.org/en-US/docs/Web/API/Storage_API/Storage_quotas_and_eviction_criteria).

Use synthetic data until recovery has been restore-tested and the signed APK
upgrade rehearsal has passed. See the [roadmap](docs/ROADMAP.md).

## Owner-controlled APK signing

The owner manages the signing key and its private backup. First obtain the
previous APK (or pull the installed APK from the authorized test device) and
run `apksigner verify --print-certs previous.apk`. Use the same command on the
intended APK and compare signer certificate SHA-256 digests before installing.
An in-place rehearsal requires the approved matching certificate, the app ID
`com.matijaburic.gymlog` and an increasing version code. A mismatched signer
requires separate owner authorization for a clean test installation.
[APK signature verification](https://developer.android.com/tools/apksigner).
[Android versioning](https://developer.android.com/studio/publish/versioning).

For an owner-authorized signing run, set `GYMLOG_ANDROID_SIGNING=persistent`
and supply `GYMLOG_KEYSTORE_PATH`, `GYMLOG_KEYSTORE_PASSWORD`,
`GYMLOG_KEY_ALIAS` and `GYMLOG_KEY_PASSWORD` through the owner's secure local
environment. The keystore path must be absolute and outside the checkout.
The build fails if any input is missing. Build from a trusted local shell
with Gradle's daemon, build cache and configuration cache disabled. Use
`GRADLE_OPTS="-Dorg.gradle.daemon=false -Dorg.gradle.caching=false -Dorg.gradle.configuration-cache=false"`
for that invocation. Keep private signing inputs, their environment files and
any temporary copies out of Git, logs, caches and artifacts. The manual
GitHub APK workflow uses debug signing for synthetic data.
[Android app signing](https://developer.android.com/studio/publish/app-signing).

For acceptance, compare the certificates and use `adb install -r` with the
newer APK on the authorized test target. Rehearse the Phase 2 to Phase 3 theme
upgrade, then repeat with two Phase 3 APKs using increasing build numbers.
Use a synthetic completed workout, an active draft with a partial input, and
the light theme. After updating, check the theme, draft, history and a force-stop
and restart. For web, open a completed workout and a draft in the same browser
profile before replacing the served build at the same origin. Reload and verify
both records and the theme. Use two tabs to verify that an old revision cannot
save over a newer edit or recreate a finished draft.
