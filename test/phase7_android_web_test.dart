@TestOn('browser')
library;

import 'package:cloud_firestore_web/cloud_firestore_web.dart';
import 'package:firebase_auth_web/firebase_auth_web.dart';
import 'package:firebase_core_web/firebase_core_web.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';

import 'support/phase7_cross_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'real Chrome receives Android records and writes reverse records',
    () async {
      FirebaseCoreWeb.registerWith(webPluginRegistrar);
      FirebaseAuthWeb.registerWith(webPluginRegistrar);
      FirebaseFirestoreWeb.registerWith(webPluginRegistrar);
      await crossPlatformAcceptance();
    },
    skip: crossPhase != 'web',
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
