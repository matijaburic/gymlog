# GymLog development guidelines

- Work only in this repository. Branch from `main` and submit focused pull requests.
  Leave merging, releases and deployments to explicit owner approval.
- Keep code, comments and documentation in English. Use Croatian for all
  user-facing text, including tooltips and accessibility labels.
- Use stable Flutter and commit `pubspec.lock`. Keep Android and web working.
  Preserve the Android application ID `com.matijaburic.gymlog`.
- Organize changes under the relevant directory in `lib/features/`. Keep
  routing and themes in `lib/app/`, use Riverpod for state and GoRouter for
  navigation. Keep Firebase dependencies behind injectable interfaces.
- Preserve dark-by-default and light themes, generous touch targets, narrow
  phone layouts and responsive web views. Exercise the app through its normal
  entry point in addition to writing tests.
- This is a public repository. Never commit credentials, signing material,
  personal workout data, user exports or Firebase configuration. Review
  staged changes and artifacts. Do not provision paid resources.
- Use empty states until actual data is available. Keep Phase 1 limited to
  initialization. Logging, the exercise catalog, imports and analytics need
  separate tasks.
- Run `flutter pub get --enforce-lockfile`, `dart format --output=none --set-exit-if-changed lib test`,
  `flutter analyze --no-pub` and `flutter test --no-pub` before submission.
  Build affected platforms locally where possible and report verification gaps.
- Keep the APK and web workflows separate and manual. Avoid unnecessary runs.
  Never add automatic deployment or publishing.
