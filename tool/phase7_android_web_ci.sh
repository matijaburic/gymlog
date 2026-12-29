#!/usr/bin/env bash
# Synthetic run only: one fresh Auth/Firestore emulator database, Android
# debug app on the disposable emulator, actual Chrome, and Android recovery.
set -euo pipefail
test "${GYMLOG_ANDROID_SIGNING:-}" = debug
test "${GITHUB_ACTIONS:-}" = true
adb -s emulator-5554 shell getprop ro.kernel.qemu | tr -d '\r' | grep -qx 1
flutter test --no-pub -d emulator-5554 --dart-define=GYMLOG_CROSS_PHASE=android-seed integration_test/phase7_android_test.dart
flutter test --no-pub --platform chrome --dart-define=GYMLOG_CROSS_PHASE=web test/phase7_android_web_test.dart
flutter test --no-pub -d emulator-5554 --dart-define=GYMLOG_CROSS_PHASE=android-verify integration_test/phase7_android_test.dart
