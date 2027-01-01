import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../core/backend.dart';
import '../workout/workout_session.dart';
import '../workout/exercise.dart';
import '../workout/custom_exercise.dart';
import '../workout/custom_catalog_store.dart';
import '../health/health_record.dart';
import '../health/health_sync.dart';
import '../trainer/trainer_roster.dart';
import '../trainer/coaching_subject.dart';
import '../trainer/coaching_link.dart';
import '../trainer/personal_workout_sharing.dart';
import '../trainer/trainer_feedback.dart';
import '../workout/workout_repository.dart' show newWorkoutId;
import '../profile/registration_role.dart';
import '../programs/plan_sync.dart';
import '../programs/linked_programs.dart';
import '../programs/linked_workouts.dart';
import '../programs/training_program.dart';
import 'sync_backend.dart';
import 'workout_wire.dart';
import 'linked_result_proof.dart';

const _project = 'demo-gymlog';
const _server = GetOptions(source: Source.server);
const _deadline = Duration(seconds: 15);
const _pageSize = 50;

Future<BackendBootstrap> bootstrapBackend({
  String mode = const String.fromEnvironment(
    'GYMLOG_BACKEND',
    defaultValue: 'local',
  ),
  FirebaseOptions? testOptions,
  // Only for the synthetic emulator acceptance test; production still fails closed.
  bool rethrowEmulatorErrors = false,
}) async {
  if (mode == 'local') return (configured: false, backend: null);
  try {
    final emulator = mode == 'emulator';
    if (!emulator && mode != 'firebase') {
      throw const FormatException('Unknown backend mode');
    }
    const hostOverride = String.fromEnvironment('GYMLOG_EMULATOR_HOST');
    final host = hostOverride.isNotEmpty
        ? hostOverride
        : kIsWeb
        ? '127.0.0.1'
        : '10.0.2.2';
    if (emulator &&
        ((!kIsWeb &&
                (defaultTargetPlatform != TargetPlatform.android ||
                    !kDebugMode)) ||
            (host != '127.0.0.1' && host != '10.0.2.2'))) {
      throw const FormatException('Unsupported emulator target');
    }
    final app = emulator
        ? await Firebase.initializeApp(demoProjectId: _project)
              .timeout(_deadline)
        : await Firebase.initializeApp(
            name: 'gymlog-firebase',
            options: testOptions ?? _configuredOptions(),
          ).timeout(_deadline);
    // FlutterFire's native Firestore platform delegate resolves Firebase.app()
    // even when instanceFor() receives a named app. A Dart-only configured
    // APK has no native default app. Initialize the same project as default
    // before touching any plugin, but keep the existing named app for Auth
    // and Firestore so a previously persisted named login stays unchanged.
    final defaultApp = await Firebase.initializeApp(options: app.options)
        .timeout(_deadline);
    if (defaultApp.options.projectId != app.options.projectId ||
        defaultApp.options.appId != app.options.appId ||
        defaultApp.options.apiKey != app.options.apiKey ||
        defaultApp.options.messagingSenderId != app.options.messagingSenderId) {
      throw const FormatException('Unexpected default Firebase configuration');
    }
    final auth = FirebaseAuth.instanceFor(app: app);
    final firestore = FirebaseFirestore.instanceFor(app: app);
    firestore.settings = const Settings(persistenceEnabled: false);
    if (emulator) {
      firestore.useFirestoreEmulator(host, 8080, automaticHostMapping: false);
      await auth
          .useAuthEmulator(host, 9099, automaticHostMapping: false)
          .timeout(_deadline);
    }
    return (
      configured: true,
      backend: (
        environment: mode,
        project: app.options.projectId,
        accounts: _FirebaseAccounts(auth, firestore),
        workouts: _FirestoreWorkouts(firestore),
      ),
    );
  } catch (_) {
    if (mode == 'emulator' && rethrowEmulatorErrors) rethrow;
    return (configured: true, backend: null);
  }
}

FirebaseOptions _configuredOptions() {
  const project = String.fromEnvironment('GYMLOG_FIREBASE_PROJECT_ID');
  const appId = String.fromEnvironment('GYMLOG_FIREBASE_APP_ID');
  const sender = String.fromEnvironment('GYMLOG_FIREBASE_SENDER_ID');
  const key = String.fromEnvironment('GYMLOG_FIREBASE_API_KEY');
  const authDomain = String.fromEnvironment('GYMLOG_FIREBASE_AUTH_DOMAIN');
  if (project.isEmpty ||
      project.startsWith('demo-') ||
      appId.isEmpty ||
      sender.isEmpty ||
      key.isEmpty ||
      (kIsWeb && authDomain.isEmpty)) {
    throw const FormatException('Incomplete Firebase configuration');
  }
  return const FirebaseOptions(
    apiKey: key,
    appId: appId,
    messagingSenderId: sender,
    projectId: project,
    authDomain: kIsWeb ? authDomain : null,
  );
}

class _FirebaseAccounts
    implements
        AccountSource,
        TrainerRosterSource,
        CoachingWorkspaceSource,
        AccountRegistrationSource,
        CoachingLinkSource,
        CustomCatalogSource,
        PlanCloudSource,
        LinkedProgramSource,
        LinkedWorkoutSource,
        TrainerFeedbackSource,
        PersonalWorkoutShareSource {
  _FirebaseAccounts(this._auth, this._firestore);

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  @override
  String? get currentUid => _auth.currentUser?.uid;

  static AccountIdentity _identity(User user) =>
      (uid: user.uid, email: user.email, verified: user.emailVerified);

  User _user(String uid) {
    final user = _auth.currentUser;
    if (user == null || user.uid != uid) {
      throw const BackendFailure(BackendFailureKind.session);
    }
    return user;
  }

  @override
  Stream<AccountIdentity?> watchIdentity() => _auth.authStateChanges().map(
    (user) => user == null ? null : _identity(user),
  );

  @override
  Stream<String?> watchUserId() => watchIdentity().map((user) => user?.uid);

  @override
  Future<AccountIdentity> refreshIdentity(String uid) => _call(() async {
    await _user(uid).reload();
    final user = _user(uid);
    if (user.emailVerified) await user.getIdToken(true);
    return _identity(_user(uid));
  });

  @override
  Future<bool> fetchAdmission(String uid) => _call(() async {
    _user(uid);
    final access = await _firestore
        .collection('syncAccess')
        .doc(uid)
        .get(_server);
    _user(uid);
    if (access.metadata.isFromCache || access.metadata.hasPendingWrites) {
      throw const BackendFailure(BackendFailureKind.network);
    }
    return access.data()?['enabled'] == true;
  });

  DocumentReference<Map<String, dynamic>> _trainer(String uid) =>
      _firestore.collection('trainerProfiles').doc(uid);

  CollectionReference<Map<String, dynamic>> _clients(String uid) =>
      _trainer(uid).collection('clients');

  bool _validTrainer(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
    String uid,
  ) {
    final data = snapshot.data();
    return data != null &&
        data.length == 4 &&
        data['schemaVersion'] is int &&
        data['schemaVersion'] == 1 &&
        data['ownerUid'] == uid &&
        data['role'] == 'trainer' &&
        data['createdAt'] is Timestamp;
  }

  ClientProfile _readClient(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
    String uid,
  ) {
    final data = <String, Object?>{...?snapshot.data()};
    if (data.remove('createdAt') is! Timestamp ||
        data.remove('updatedAt') is! Timestamp) {
      throw const FormatException('Missing client timestamps');
    }
    return ClientProfile.fromWire(data, uid: uid, id: snapshot.id);
  }

  CollectionReference<Map<String, dynamic>> _customCatalog(String uid) =>
      _firestore.collection('users').doc(uid).collection('customExercises');

  Exercise _readCustomExercise(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
    String uid,
  ) {
    final data = <String, Object?>{...?snapshot.data()};
    if (data.remove('ownerUid') != uid ||
        data.remove('createdAt') is! Timestamp) {
      throw const FormatException('Invalid catalog owner or timestamp');
    }
    return decodeCustomExercise(data, snapshot.id);
  }

  CollectionReference<Map<String, dynamic>> _plans(PlanScope scope) =>
      switch (scope.kind) {
        PlanCollection.template =>
          _firestore
              .collection('users')
              .doc(scope.ownerUid)
              .collection('workoutTemplates'),
        PlanCollection.program => _trainer(
          scope.ownerUid,
        ).collection('trainingPrograms'),
        PlanCollection.assignment =>
          _trainer(scope.ownerUid)
              .collection('coachingSubjects')
              .doc(scope.clientId!)
              .collection('programAssignments'),
      };

  CloudPlan _readPlan(
    PlanScope scope,
    DocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();
    if (data == null ||
        data.length != 7 ||
        data['schemaVersion'] is! int ||
        data['schemaVersion'] != 1 ||
        data['ownerUid'] != scope.ownerUid ||
        data['kind'] != scope.kind.name ||
        data['id'] != document.id ||
        data['revision'] is! int ||
        data['payload'] is! String ||
        data['serverUpdatedAt'] is! Timestamp) {
      throw const FormatException('Invalid cloud plan envelope');
    }
    return checkedCloudPlan(scope, (
      id: document.id,
      revision: data['revision'] as int,
      payload: data['payload'] as String,
    ));
  }

  @override
  Future<List<CloudPlan>?> readPlans(PlanScope scope, void Function() check) =>
      _call(() async {
        check();
        _user(scope.ownerUid);
        final gate = await _firestore
            .collection('syncAccess')
            .doc(scope.ownerUid)
            .get(_server);
        check();
        _user(scope.ownerUid);
        if (gate.metadata.isFromCache || gate.metadata.hasPendingWrites) {
          throw const BackendFailure(BackendFailureKind.network);
        }
        if (gate.data()?['enabled'] != true) {
          throw const PlanAccountDenied();
        }
        if (gate.data()?['planSync'] != true) return null;
        final result = <CloudPlan>[];
        DocumentSnapshot<Map<String, dynamic>>? cursor;
        while (true) {
          check();
          _user(scope.ownerUid);
          var query = _plans(scope)
              .orderBy(FieldPath.documentId)
              .limit(_pageSize);
          if (cursor != null) query = query.startAfterDocument(cursor);
          final page = await query.get(_server);
          check();
          _user(scope.ownerUid);
          if (page.metadata.isFromCache || page.metadata.hasPendingWrites) {
            throw const BackendFailure(BackendFailureKind.network);
          }
          result.addAll(page.docs.map((doc) => _readPlan(scope, doc)));
          if (result.length > maxPlanRows) {
            throw const FormatException('Plan collection too large');
          }
          if (page.docs.length < _pageSize) break;
          cursor = page.docs.last;
        }
        return List.unmodifiable(result);
      });

  @override
  Future<CloudPlan> writePlan(
    PlanScope scope, {
    required CloudPlan? expected,
    required String id,
    required String payload,
    required void Function() check,
  }) => _call(() async {
    check();
    _user(scope.ownerUid);
    final normalized = canonicalPlanPayload(scope, id, payload);
    if (expected != null &&
        (expected.id != id ||
            expected.revision >= maxPlanRevision ||
            scope.kind == PlanCollection.assignment)) {
      throw const CloudPlanConflict();
    }
    final doc = _plans(scope).doc(id);
    final next = (
      id: id,
      revision: (expected?.revision ?? 0) + 1,
      payload: normalized,
    );
    final saved = await _firestore.runTransaction((transaction) async {
      check();
      _user(scope.ownerUid);
      final gate = await transaction.get(
        _firestore.collection('syncAccess').doc(scope.ownerUid),
      );
      check();
      _user(scope.ownerUid);
      if (gate.data()?['enabled'] != true) {
        throw const PlanAccountDenied();
      }
      if (gate.data()?['planSync'] != true) throw const CloudPlanDisabled();
      final existing = await transaction.get(doc);
      check();
      _user(scope.ownerUid);
      final current = existing.exists ? _readPlan(scope, existing) : null;
      // Identical committed retry is safe even if its acknowledgment was lost.
      if (current == next) return next;
      if (current != expected) throw const CloudPlanConflict();
      transaction.set(doc, {
        'schemaVersion': 1,
        'ownerUid': scope.ownerUid,
        'kind': scope.kind.name,
        'id': id,
        'revision': next.revision,
        'payload': next.payload,
        'serverUpdatedAt': FieldValue.serverTimestamp(),
      });
      return next;
    });
    check();
    _user(scope.ownerUid);
    return saved;
  });

  @override
  Future<List<Exercise>?> readCustomCatalog(
    String uid,
    void Function() check,
  ) => _call(() async {
    check();
    _user(uid);
    final gate = await _firestore
        .collection('syncAccess')
        .doc(uid)
        .get(_server);
    check();
    _user(uid);
    if (gate.metadata.isFromCache || gate.metadata.hasPendingWrites) {
      throw const BackendFailure(BackendFailureKind.network);
    }
    if (gate.data()?['enabled'] != true) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    if (gate.data()?['customExercises'] != true) return null;
    final catalog = <Exercise>[];
    DocumentSnapshot<Map<String, dynamic>>? cursor;
    while (true) {
      check();
      Query<Map<String, dynamic>> query = _customCatalog(uid)
          .orderBy(FieldPath.documentId)
          .limit(_pageSize);
      if (cursor != null) query = query.startAfterDocument(cursor);
      final page = await query.get(_server);
      check();
      _user(uid);
      if (page.metadata.isFromCache || page.metadata.hasPendingWrites) {
        throw const BackendFailure(BackendFailureKind.network);
      }
      catalog.addAll(page.docs.map((doc) => _readCustomExercise(doc, uid)));
      if (catalog.length > 1000) {
        throw const FormatException('Catalog too large');
      }
      if (page.docs.length < _pageSize) break;
      cursor = page.docs.last;
    }
    return List.unmodifiable(catalog);
  }, bounded: false);

  @override
  Future<Exercise> createCustomExercise(
    String uid,
    Exercise proposed,
    void Function() check,
  ) => _call(() async {
    final key = customExerciseKey(proposed);
    final doc = _customCatalog(uid).doc(key);
    check();
    _user(uid);
    final result = await _firestore.runTransaction((transaction) async {
      check();
      _user(uid);
      final gate = await transaction.get(
        _firestore.collection('syncAccess').doc(uid),
      );
      check();
      _user(uid);
      if (gate.data()?['enabled'] != true ||
          gate.data()?['customExercises'] != true) {
        throw const BackendFailure(BackendFailureKind.access);
      }
      final existing = await transaction.get(doc);
      check();
      _user(uid);
      if (existing.exists) {
        final saved = _readCustomExercise(existing, uid);
        if (saved.id != proposed.id) throw const CustomExerciseConflict();
        return saved;
      }
      transaction.set(doc, {
        ...encodeCustomExercise(proposed),
        'ownerUid': uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
      return proposed;
    });
    check();
    _user(uid);
    return result;
  });

  @override
  Future<TrainerRoster> readRoster(
    String uid,
    void Function() check, {
    required bool includeClients,
  }) => _call(() async {
    check();
    _user(uid);
    final gate = await _firestore
        .collection('syncAccess')
        .doc(uid)
        .get(_server);
    check();
    if (gate.metadata.isFromCache || gate.metadata.hasPendingWrites) {
      throw const BackendFailure(BackendFailureKind.network);
    }
    if (gate.data()?['enabled'] != true) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    if (gate.data()?['trainerRoster'] != true) {
      return const TrainerRoster(available: false, trainer: false);
    }
    final role = await _trainer(uid).get(_server);
    check();
    _user(uid);
    if (role.metadata.isFromCache || role.metadata.hasPendingWrites) {
      throw const BackendFailure(BackendFailureKind.network);
    }
    if (!role.exists) {
      return const TrainerRoster(available: true, trainer: false);
    }
    if (!_validTrainer(role, uid)) {
      throw const FormatException('Invalid trainer profile');
    }
    if (!includeClients) {
      return TrainerRoster(
        available: true,
        trainer: true,
        coachingAvailable: gate.data()?['coachingWorkspace'] == true,
      );
    }
    final profiles = <ClientProfile>[];
    DocumentSnapshot<Map<String, dynamic>>? cursor;
    while (true) {
      check();
      Query<Map<String, dynamic>> query = _clients(uid)
          .orderBy(FieldPath.documentId)
          .limit(_pageSize);
      if (cursor != null) query = query.startAfterDocument(cursor);
      final page = await query.get(_server);
      check();
      _user(uid);
      if (page.metadata.isFromCache || page.metadata.hasPendingWrites) {
        throw const BackendFailure(BackendFailureKind.network);
      }
      profiles.addAll(page.docs.map((doc) => _readClient(doc, uid)));
      if (page.docs.length < _pageSize) break;
      cursor = page.docs.last;
    }
    profiles.sort((a, b) {
      final name = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return name == 0 ? a.id.compareTo(b.id) : name;
    });
    return TrainerRoster(
      available: true,
      trainer: true,
      coachingAvailable: gate.data()?['coachingWorkspace'] == true,
      clients: List.unmodifiable(profiles),
    );
  });

  DocumentReference<Map<String, dynamic>> _coaching(
    String uid,
    String clientId,
  ) => _trainer(uid).collection('coachingSubjects').doc(clientId);

  bool _validUnlinkedSubject(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
    String uid,
    String clientId,
  ) {
    final data = snapshot.data();
    return data != null &&
        data.length == 6 &&
        data['schemaVersion'] is int &&
        data['schemaVersion'] == 1 &&
        data['trainerUid'] == uid &&
        data['clientId'] == clientId &&
        data['state'] == 'unlinked' &&
        data.containsKey('linkedUid') &&
        data['linkedUid'] == null &&
        data['createdAt'] is Timestamp;
  }

  bool _validLinkedSubject(
    Map<String, dynamic>? d,
    String uid,
    String clientId,
  ) =>
      d != null &&
      d.length == 9 &&
      d['schemaVersion'] == 2 &&
      d['schemaVersion'] is int &&
      d['trainerUid'] == uid &&
      d['clientId'] == clientId &&
      d['linkedUid'] is String &&
      d['linkedUid'] != uid &&
      d['inviteId'] is String &&
      coachingTokenPattern.hasMatch(d['inviteId'] as String) &&
      d['createdAt'] is Timestamp &&
      d['linkedAt'] is Timestamp &&
      ((d['state'] == 'linked' &&
              d.containsKey('revokedAt') &&
              d['revokedAt'] == null) ||
          (d['state'] == 'revoked' && d['revokedAt'] is Timestamp));

  @override
  Future<OpenCoachingSubject> openCoachingSubject(
    String trainerUid,
    String clientId,
    void Function() check,
  ) => _call(() async {
    check();
    _user(trainerUid);
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(clientId)) {
      throw const FormatException('Invalid client ID');
    }
    final subjectDoc = _coaching(trainerUid, clientId);
    final clientDoc = _clients(trainerUid).doc(clientId);
    // All reads are server transaction reads. Even a previously created
    // subject must be re-authorized before opening its local workspace.
    final subject = await _firestore.runTransaction((transaction) async {
      check();
      _user(trainerUid);
      final gate = await transaction.get(
        _firestore.collection('syncAccess').doc(trainerUid),
      );
      check();
      if (gate.data()?['enabled'] != true ||
          gate.data()?['trainerRoster'] != true ||
          gate.data()?['coachingWorkspace'] != true) {
        throw const BackendFailure(BackendFailureKind.access);
      }
      final role = await transaction.get(_trainer(trainerUid));
      check();
      if (!_validTrainer(role, trainerUid)) {
        throw const BackendFailure(BackendFailureKind.access);
      }
      final client = _readClient(await transaction.get(clientDoc), trainerUid);
      check();
      if (client.archived) {
        throw const BackendFailure(BackendFailureKind.access);
      }
      final existing = await transaction.get(subjectDoc);
      check();
      if (existing.exists) {
        final data = existing.data();
        // An older reader fails closed on schema 2; the compatible trainer
        // uses the same subject and immutable historical author UID.
        if (!_validUnlinkedSubject(existing, trainerUid, clientId) &&
            !(gate.data()?['coachingLink'] == true &&
                _validLinkedSubject(data, trainerUid, clientId) &&
                data?['state'] == 'linked')) {
          throw const BackendFailure(BackendFailureKind.access);
        }
      } else {
        transaction.set(subjectDoc, {
          'schemaVersion': 1,
          'trainerUid': trainerUid,
          'clientId': clientId,
          'state': 'unlinked',
          'linkedUid': null,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
      return CoachingSubject(
        trainerUid: trainerUid,
        clientId: clientId,
        name: client.name,
      );
    }, timeout: _deadline);
    check();
    _user(trainerUid);
    return (
      subject: subject,
      remote: _FirestoreWorkouts(_firestore, subject: subject),
    );
  });

  @override
  Future<void> enableTrainer(String uid, void Function() check) =>
      _call(() async {
        check();
        _user(uid);
        final doc = _trainer(uid);
        await _firestore.runTransaction((transaction) async {
          check();
          _user(uid);
          final existing = await transaction.get(doc);
          check();
          if (existing.exists) {
            if (!_validTrainer(existing, uid)) {
              throw const FormatException('Invalid trainer profile');
            }
            return;
          }
          transaction.set(doc, {
            'schemaVersion': 1,
            'ownerUid': uid,
            'role': 'trainer',
            'createdAt': FieldValue.serverTimestamp(),
          });
        }, timeout: _deadline);
        check();
      });

  @override
  Future<bool> saveClient(
    String uid,
    ClientProfile? base,
    ClientProfile proposed,
    void Function() check,
  ) => _call(() async {
    check();
    _user(uid);
    if (base == null
        ? proposed.revision != 0 || proposed.archived
        : base.id != proposed.id || proposed.revision != base.revision + 1) {
      throw const FormatException('Invalid client revision');
    }
    final doc = _clients(uid).doc(proposed.id);
    final confirmed = await _firestore.runTransaction((transaction) async {
      check();
      _user(uid);
      final existing = await transaction.get(doc);
      check();
      if (existing.exists) {
        final remote = _readClient(existing, uid);
        // A lost acknowledgement can be retried without creating a duplicate.
        if (remote.sameAs(proposed)) return true;
        if (base == null || !remote.sameAs(base)) return false;
      } else if (base != null) {
        return false;
      }
      check();
      transaction.set(doc, {
        ...proposed.toWire(uid),
        'createdAt': existing.exists
            ? existing.data()!['createdAt']
            : FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return true;
    }, timeout: _deadline);
    check();
    return confirmed;
  });

  DocumentReference<Map<String, dynamic>> _invite(String token) {
    if (!coachingTokenPattern.hasMatch(token)) {
      throw const FormatException('Invalid invitation code');
    }
    return _firestore.collection('coachingInvites').doc(token);
  }

  CollectionReference<Map<String, dynamic>> _memberships(String uid) =>
      _firestore.collection('users').doc(uid).collection('coachingMemberships');

  void _linkCheck(String uid, void Function() check) {
    check();
    if (!_user(uid).emailVerified) {
      throw const BackendFailure(BackendFailureKind.access);
    }
  }

  Future<DocumentSnapshot<Map<String, dynamic>>> _linkGet(
    DocumentReference<Map<String, dynamic>> doc,
    String uid,
    void Function() check,
  ) async {
    _linkCheck(uid, check);
    final snap = await doc.get(_server);
    _linkCheck(uid, check);
    if (snap.metadata.isFromCache || snap.metadata.hasPendingWrites) {
      throw const BackendFailure(BackendFailureKind.network);
    }
    return snap;
  }

  @override
  Future<bool> linkCapability(String uid, void Function() check) =>
      _call(() async {
        final snap = await _linkGet(
          _firestore.collection('syncAccess').doc(uid),
          uid,
          check,
        );
        return snap.data()?['enabled'] == true &&
            snap.data()?['coachingLink'] == true;
      });

  @override
  Future<CoachingLinkStatus> trainerLinkStatus(
    String trainerUid,
    String clientId,
    void Function() check,
  ) => _call(() async {
    if (!coachingTokenPattern.hasMatch(clientId)) {
      throw const FormatException('Invalid client ID');
    }
    final snap = await _linkGet(
      _coaching(trainerUid, clientId),
      trainerUid,
      check,
    );
    if (!snap.exists || _validUnlinkedSubject(snap, trainerUid, clientId)) {
      return CoachingLinkStatus.unlinked;
    }
    if (!_validLinkedSubject(snap.data(), trainerUid, clientId)) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    return snap.data()?['state'] == 'revoked'
        ? CoachingLinkStatus.revoked
        : CoachingLinkStatus.linked;
  });

  @override
  Future<CoachingInvitation> issueInvitation(
    String trainerUid,
    String clientId,
    void Function() check,
  ) => _call(() async {
    if (!await linkCapability(trainerUid, check)) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    // Ensure the exact subject exists and is freshly authorized, but do not
    // change the trainer's selected local workspace or read its history.
    await openCoachingSubject(trainerUid, clientId, check);
    final subject = await _linkGet(
      _coaching(trainerUid, clientId),
      trainerUid,
      check,
    );
    if (!_validUnlinkedSubject(subject, trainerUid, clientId)) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    final token = newWorkoutId();
    final expiry = DateTime.now().toUtc().add(const Duration(hours: 1));
    await _firestore.runTransaction((tx) async {
      _linkCheck(trainerUid, check);
      final active = await tx.get(_coaching(trainerUid, clientId));
      _linkCheck(trainerUid, check);
      if (!_validUnlinkedSubject(active, trainerUid, clientId)) {
        throw const BackendFailure(BackendFailureKind.access);
      }
      tx.set(_invite(token), {
        'schemaVersion': 1,
        'trainerUid': trainerUid,
        'clientId': clientId,
        'state': 'open',
        'createdAt': FieldValue.serverTimestamp(),
        'expiresAt': Timestamp.fromDate(expiry),
        'claimedUid': null,
        'claimedAt': null,
      });
    }, timeout: _deadline);
    final snap = await _linkGet(_invite(token), trainerUid, check);
    return _readInvitation(snap, allowTrainer: trainerUid);
  });

  CoachingInvitation _readInvitation(
    DocumentSnapshot<Map<String, dynamic>> snap, {
    String? allowTrainer,
  }) {
    final d = snap.data();
    if (d == null ||
        d.length != 8 ||
        d['schemaVersion'] != 1 ||
        d['state'] != 'open' ||
        d['trainerUid'] is! String ||
        d['clientId'] is! String ||
        d['createdAt'] is! Timestamp ||
        d['expiresAt'] is! Timestamp ||
        !d.containsKey('claimedUid') ||
        d['claimedUid'] != null ||
        !d.containsKey('claimedAt') ||
        d['claimedAt'] != null ||
        (allowTrainer != null && d['trainerUid'] != allowTrainer)) {
      throw const FormatException('Invalid invitation');
    }
    return CoachingInvitation(
      token: snap.id,
      trainerUid: d['trainerUid'] as String,
      clientId: d['clientId'] as String,
      expiresAt: (d['expiresAt'] as Timestamp).toDate(),
    );
  }

  @override
  Future<void> cancelInvitation(
    String trainerUid,
    String token,
    void Function() check,
  ) => _call(() async {
    await _firestore.runTransaction((tx) async {
      _linkCheck(trainerUid, check);
      final snap = await tx.get(_invite(token));
      _linkCheck(trainerUid, check);
      if (snap.data()?['trainerUid'] != trainerUid) {
        throw const BackendFailure(BackendFailureKind.access);
      }
      if (snap.data()?['state'] == 'cancelled') return;
      if (snap.data()?['state'] != 'open') {
        throw const BackendFailure(BackendFailureKind.access);
      }
      tx.update(_invite(token), {'state': 'cancelled'});
    }, timeout: _deadline);
    _linkCheck(trainerUid, check);
  });

  @override
  Future<CoachingInvitation> previewInvitation(
    String clientUid,
    String token,
    void Function() check,
  ) => _call(() async {
    final invite = _readInvitation(
      await _linkGet(_invite(token), clientUid, check),
    );
    if (invite.trainerUid == clientUid) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    return invite;
  });

  CoachingMembership _readMembership(
    DocumentSnapshot<Map<String, dynamic>> snap,
    String uid,
  ) {
    final d = snap.data();
    if (d == null ||
        d.length != 6 ||
        d['schemaVersion'] != 1 ||
        d['clientUid'] != uid ||
        d['inviteId'] != snap.id ||
        d['trainerUid'] is! String ||
        d['clientId'] is! String ||
        d['linkedAt'] is! Timestamp) {
      throw const FormatException('Invalid membership');
    }
    return CoachingMembership(
      token: snap.id,
      clientUid: uid,
      trainerUid: d['trainerUid'] as String,
      clientId: d['clientId'] as String,
      linkedAt: (d['linkedAt'] as Timestamp).toDate(),
    );
  }

  Future<bool> _membershipState(
    String uid,
    CoachingMembership member,
    void Function() check,
  ) async {
    if (member.clientUid != uid) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    final snap = await _linkGet(
      _coaching(member.trainerUid, member.clientId),
      uid,
      check,
    );
    final d = snap.data();
    if (!_validLinkedSubject(d, member.trainerUid, member.clientId) ||
        d?['linkedUid'] != uid ||
        d?['inviteId'] != member.token ||
        (d?['linkedAt'] as Timestamp?)?.toDate() != member.linkedAt) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    return d?['state'] == 'revoked';
  }

  DocumentReference<Map<String, dynamic>> _assignmentDoc(
    AssignmentDayBinding b,
  ) => _coaching(
    b.trainerUid,
    b.clientId,
  ).collection('programAssignments').doc(b.assignmentId);

  DocumentReference<Map<String, dynamic>> _bindingDoc(AssignmentDayBinding b) =>
      _assignmentDoc(b).collection('days').doc(b.dayId);

  DocumentReference<Map<String, dynamic>> _grantDoc(AssignmentDayBinding b) =>
      _coaching(
        b.trainerUid,
        b.clientId,
      ).collection('assignedDayGrants').doc(b.workoutId);

  Map<String, Object?> _bindingFields(AssignmentDayBinding b) => {
    'schemaVersion': 1,
    'trainerUid': b.trainerUid,
    'clientId': b.clientId,
    'assignmentId': b.assignmentId,
    'dayId': b.dayId,
    'workoutId': b.workoutId,
  };

  Timestamp _verifiedBinding(
    DocumentSnapshot<Map<String, dynamic>> snap,
    AssignmentDayBinding b,
  ) {
    final d = snap.data();
    final fields = _bindingFields(b);
    if (d == null ||
        d.length != 7 ||
        d['schemaVersion'] is! int ||
        d['serverCreatedAt'] is! Timestamp ||
        fields.entries.any((e) => d[e.key] != e.value)) {
      throw const CloudPlanConflict();
    }
    return d['serverCreatedAt'] as Timestamp;
  }

  @override
  Future<bool> canPublishPlanDays(String trainerUid, void Function() check) =>
      _call(() async {
        final snap = await _linkGet(
          _firestore.collection('syncAccess').doc(trainerUid),
          trainerUid,
          check,
        );
        final d = snap.data();
        return d?['enabled'] == true &&
            d?['planSync'] == true &&
            d?['linkedExecution'] == true &&
            d?['trainerRoster'] == true &&
            d?['coachingWorkspace'] == true;
      });

  @override
  Future<void> publishPlanDays(
    AssignedProgram assignment,
    void Function() check,
  ) async {
    final uid = assignment.trainerUid;
    if (!await canPublishPlanDays(uid, check)) throw const CloudPlanDisabled();
    // Validate every ID before writing a single pair. Never regenerate legacy
    // or malformed reserved IDs. Each transaction has only two writes, and
    // can safely resume at the next missing pair after a network interruption.
    final bindings = [
      for (final day in assignment.program.days)
        assignmentDayBinding(assignment, day.id),
    ];
    final scope = PlanScope(
      uid,
      PlanCollection.assignment,
      clientId: assignment.clientId,
    );
    final expected = canonicalPlanPayload(
      scope,
      assignment.id,
      jsonEncode(assignment.toMap()),
    );
    await _call(() async {
      final existing = await _linkGet(
        _assignmentDoc(bindings.first),
        uid,
        check,
      );
      if (_readPlan(scope, existing).payload != expected) {
        throw const CloudPlanConflict();
      }
    });
    for (final b in bindings) {
      await _call(() async {
        await _firestore.runTransaction((tx) async {
          _linkCheck(uid, check);
          final forward = await tx.get(_bindingDoc(b));
          _linkCheck(uid, check);
          final reverse = await tx.get(_grantDoc(b));
          _linkCheck(uid, check);
          if (forward.exists || reverse.exists) {
            if (!forward.exists ||
                !reverse.exists ||
                _verifiedBinding(forward, b) != _verifiedBinding(reverse, b)) {
              throw const CloudPlanConflict();
            }
            return;
          }
          final d = {
            ..._bindingFields(b),
            'serverCreatedAt': FieldValue.serverTimestamp(),
          };
          tx.set(_bindingDoc(b), d);
          tx.set(_grantDoc(b), d);
        }, timeout: _deadline);
        _linkCheck(uid, check);
      });
    }
  }

  Future<bool> _currentMember(
    String uid,
    CoachingMembership member,
    void Function() check,
  ) async {
    final receipt = _readMembership(
      await _linkGet(_memberships(uid).doc(member.token), uid, check),
      uid,
    );
    if (receipt.trainerUid != member.trainerUid ||
        receipt.clientId != member.clientId ||
        receipt.linkedAt != member.linkedAt ||
        receipt.clientUid != member.clientUid) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    return _membershipState(uid, member, check);
  }

  DocumentReference<Map<String, dynamic>> _consentDoc(CoachingMembership m) =>
      _coaching(
        m.trainerUid,
        m.clientId,
      ).collection('executionConsents').doc(m.token);

  bool _consentEnabled(
    DocumentSnapshot<Map<String, dynamic>> snap,
    CoachingMembership m,
  ) {
    if (!snap.exists) return false;
    final d = snap.data()!;
    if (d.length != 8 ||
        d['schemaVersion'] is! int ||
        d['schemaVersion'] != 1 ||
        d['trainerUid'] != m.trainerUid ||
        d['clientId'] != m.clientId ||
        d['clientUid'] != m.clientUid ||
        d['inviteId'] != m.token ||
        d['enabled'] is! bool ||
        d['createdAt'] is! Timestamp ||
        d['updatedAt'] is! Timestamp) {
      throw const FormatException('Invalid linked execution consent');
    }
    return d['enabled'] as bool;
  }

  @override
  Future<LinkedPlanAccess> linkedPlanAccess(
    String clientUid,
    CoachingMembership membership,
    void Function() check,
  ) => _call(() async {
    final revoked = await _currentMember(clientUid, membership, check);
    final gate = await _linkGet(
      _firestore.collection('syncAccess').doc(clientUid),
      clientUid,
      check,
    );
    if (gate.data()?['enabled'] != true) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    final consent = await _linkGet(_consentDoc(membership), clientUid, check);
    return (
      available: !revoked && gate.data()?['linkedExecution'] == true,
      consented: _consentEnabled(consent, membership),
      revoked: revoked,
    );
  });

  @override
  Future<void> setLinkedPlanConsent(
    String clientUid,
    CoachingMembership membership,
    bool enabled,
    void Function() check,
  ) => _call(() async {
    final current = await linkedPlanAccess(clientUid, membership, check);
    if (enabled && !current.available) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    final target = _consentDoc(membership);
    await _firestore.runTransaction((tx) async {
      _linkCheck(clientUid, check);
      final old = await tx.get(target);
      _linkCheck(clientUid, check);
      if (_consentEnabled(old, membership) == enabled) return;
      if (old.exists) {
        tx.update(target, {
          'enabled': enabled,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } else {
        tx.set(target, {
          'schemaVersion': 1,
          'trainerUid': membership.trainerUid,
          'clientId': membership.clientId,
          'inviteId': membership.token,
          'clientUid': clientUid,
          'enabled': true,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    }, timeout: _deadline);
    _linkCheck(clientUid, check);
    final verified = await linkedPlanAccess(clientUid, membership, check);
    if (verified.consented != enabled || (enabled && !verified.available)) {
      throw const BackendFailure(BackendFailureKind.access);
    }
  });

  AssignedProgram _linkedAssignment(
    PlanScope scope,
    DocumentSnapshot<Map<String, dynamic>> row,
  ) => AssignedProgram.fromMap(
    jsonDecode(_readPlan(scope, row).payload) as Map<String, Object?>,
  );

  @override
  Future<List<AssignedProgram>> readLinkedPrograms(
    String clientUid,
    CoachingMembership membership,
    void Function() check,
  ) => _call(() async {
    final access = await linkedPlanAccess(clientUid, membership, check);
    if (!access.available || !access.consented) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    final scope = PlanScope(
      membership.trainerUid,
      PlanCollection.assignment,
      clientId: membership.clientId,
    );
    final rows = <AssignedProgram>[];
    DocumentSnapshot<Map<String, dynamic>>? cursor;
    while (true) {
      _linkCheck(clientUid, check);
      var query = _plans(scope).orderBy(FieldPath.documentId).limit(_pageSize);
      if (cursor != null) query = query.startAfterDocument(cursor);
      final page = await query.get(_server);
      _linkCheck(clientUid, check);
      if (page.metadata.isFromCache || page.metadata.hasPendingWrites) {
        throw const BackendFailure(BackendFailureKind.network);
      }
      rows.addAll(page.docs.map((row) => _linkedAssignment(scope, row)));
      if (rows.length > maxPlanRows) {
        throw const FormatException('Too many linked assignments');
      }
      if (page.docs.length < _pageSize) break;
      cursor = page.docs.last;
    }
    final finalAccess = await linkedPlanAccess(clientUid, membership, check);
    if (!finalAccess.available || !finalAccess.consented) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    return List.unmodifiable(rows);
  });

  @override
  Future<AssignmentDayBinding> verifyLinkedDay(
    String clientUid,
    CoachingMembership membership,
    AssignedProgram assignment,
    String dayId,
    void Function() check,
  ) => _call(() async {
    final access = await linkedPlanAccess(clientUid, membership, check);
    if (!access.available ||
        !access.consented ||
        assignment.trainerUid != membership.trainerUid ||
        assignment.clientId != membership.clientId) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    final b = assignmentDayBinding(assignment, dayId);
    final scope = PlanScope(
      membership.trainerUid,
      PlanCollection.assignment,
      clientId: membership.clientId,
    );
    final expected = canonicalPlanPayload(
      scope,
      assignment.id,
      jsonEncode(assignment.toMap()),
    );
    final server = await _linkGet(_assignmentDoc(b), clientUid, check);
    if (_readPlan(scope, server).payload != expected) {
      throw const CloudPlanConflict();
    }
    final forward = await _linkGet(_bindingDoc(b), clientUid, check);
    final reverse = await _linkGet(_grantDoc(b), clientUid, check);
    if (_verifiedBinding(forward, b) != _verifiedBinding(reverse, b)) {
      throw const CloudPlanConflict();
    }
    final finalAccess = await linkedPlanAccess(clientUid, membership, check);
    if (!finalAccess.available || !finalAccess.consented) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    return b;
  });

  DocumentReference<Map<String, dynamic>> _linkedActualDoc(
    AssignmentDayBinding b,
  ) => _coaching(
    b.trainerUid,
    b.clientId,
  ).collection('workouts').doc(b.workoutId);

  @override
  Future<bool> canExecuteLinkedWorkouts(
    String clientUid,
    void Function() check,
  ) => _call(() async {
    final gate = await _linkGet(
      _firestore.collection('syncAccess').doc(clientUid),
      clientUid,
      check,
    );
    return gate.data()?['enabled'] == true &&
        gate.data()?['linkedExecution'] == true &&
        gate.data()?['linkedWorkoutWrite'] == true;
  });

  @override
  Future<List<WorkoutSession>> readLinkedActualHistory(
    String clientUid,
    CoachingMembership membership,
    void Function() check,
  ) => _call(() async {
    final initial = await linkedPlanAccess(clientUid, membership, check);
    if (!initial.available || !initial.consented) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    final rows = <WorkoutSession>[];
    for (final row in await _linkedRows(
      _coaching(
        membership.trainerUid,
        membership.clientId,
      ).collection('workouts').orderBy('completedAtMs', descending: true),
      clientUid,
      check,
    )) {
      final decoded = _FirestoreWorkouts._decodeShared(
        row,
        membership.trainerUid,
      );
      if (decoded != null) rows.add(decoded);
    }
    final finalAccess = await linkedPlanAccess(clientUid, membership, check);
    if (!finalAccess.available || !finalAccess.consented) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    return List.unmodifiable(rows);
  });

  @override
  Future<LinkedDayTarget> prepareLinkedWorkout(
    String clientUid,
    CoachingMembership membership,
    AssignedProgram assignment,
    String dayId,
    void Function() check,
  ) => _call(() async {
    final b = await verifyLinkedDay(
      clientUid,
      membership,
      assignment,
      dayId,
      check,
    );
    final snap = await _linkGet(_linkedActualDoc(b), clientUid, check);
    _linkCheck(clientUid, check);
    return (
      binding: b,
      occupied: snap.exists,
      actual: snap.exists
          ? _FirestoreWorkouts._decodeShared(snap, b.trainerUid)
          : null,
    );
  });

  @override
  Future<LinkedActualResult> uploadLinkedActual(
    String clientUid,
    CoachingMembership membership,
    AssignedProgram assignment,
    WorkoutSession session,
    void Function() check,
  ) => _call(() async {
    final a = session.linkedAuthor;
    if (a == null ||
        a.clientUid != clientUid ||
        a.trainerUid != membership.trainerUid ||
        a.clientId != membership.clientId ||
        a.assignmentId != assignment.id) {
      throw const FormatException('Wrong linked author');
    }
    final b = await verifyLinkedDay(
      clientUid,
      membership,
      assignment,
      a.dayId,
      check,
    );
    if (b.workoutId != session.id) {
      throw const FormatException('Wrong linked workout ID');
    }
    final content = encodeLinkedWorkout(session);
    final doc = _linkedActualDoc(b);
    LinkedActualResult compare(
      DocumentSnapshot<Map<String, dynamic>> existing,
    ) {
      final remote = _FirestoreWorkouts._decodeShared(existing, b.trainerUid);
      return remote != null && equivalentWorkouts(session, remote)
          ? LinkedActualResult.confirmed
          : LinkedActualResult.conflict;
    }

    final proofs = _firestore
        .collection('users')
        .doc(clientUid)
        .collection('linkedProofWorkouts')
        .doc(session.id)
        .collection('linkedProofs');
    Future<void> cleanInterruptedProofs() async {
      try {
        // Only after a canonical record is known to exist. An interrupted
        // earlier attempt can no longer be needed to create this reserved ID.
        for (var page = 0; page < 20; page++) {
          _linkCheck(clientUid, check);
          final rows = await proofs.limit(50).get(_server).timeout(_deadline);
          _linkCheck(clientUid, check);
          if (rows.metadata.isFromCache ||
              rows.metadata.hasPendingWrites ||
              rows.docs.isEmpty) {
            return;
          }
          final batch = _firestore.batch();
          for (final row in rows.docs) {
            batch.delete(row.reference);
          }
          await batch.commit().timeout(_deadline);
          if (rows.docs.length < 50) return;
        }
      } catch (_) {
        // Cleanup is optional and cannot undo a confirmed canonical result.
      }
    }

    final prior = await _linkGet(doc, clientUid, check);
    if (prior.exists) {
      await cleanInterruptedProofs();
      return compare(prior);
    }

    final proof = LinkedResultProof.build(content);
    final refs = <DocumentReference<Map<String, dynamic>>>[];
    try {
      final levels = proof.nodes.map((n) => n.level).toSet().toList()..sort();
      for (final level in levels) {
        final nodes = proof.nodes.where((n) => n.level == level).toList();
        for (var start = 0; start < nodes.length; start += 8) {
          _linkCheck(clientUid, check);
          await Future.wait(
            nodes.skip(start).take(8).map((node) async {
              _linkCheck(clientUid, check);
              final ref = proofs.doc(node.id);
              await ref.set(node.fields).timeout(_deadline);
              refs.add(ref);
            }),
          );
        }
      }
      _linkCheck(clientUid, check);
      return await _firestore.runTransaction((tx) async {
        _linkCheck(clientUid, check);
        final existing = await tx.get(doc);
        _linkCheck(clientUid, check);
        if (existing.exists) return compare(existing);
        // This transaction must match a fully verified immutable proof root.
        // The current consent and reciprocal grant are checked again by Rules.
        tx.set(doc, {
          ...content,
          'validationId': proof.rootId,
          'serverCreatedAt': FieldValue.serverTimestamp(),
        });
        return LinkedActualResult.confirmed;
      }, timeout: _deadline);
    } finally {
      // Proofs are private derived copies, never canonical workout records.
      // Cleanup is best effort; a later attempt uses new IDs and cannot be
      // blocked by an unfinished proof. Never use another account to delete.
      try {
        _linkCheck(clientUid, check);
        for (var start = 0; start < refs.length; start += 100) {
          _linkCheck(clientUid, check);
          final batch = _firestore.batch();
          for (final ref in refs.skip(start).take(100)) {
            batch.delete(ref);
          }
          await batch.commit().timeout(_deadline);
        }
      } catch (_) {
        // The canonical result and local pending record do not depend on cleanup.
      }
    }
  }, bounded: false);

  DocumentReference<Map<String, dynamic>> _feedbackWorkoutDoc(
    String trainerUid,
    String clientId,
    String workoutId,
  ) {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(workoutId) ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(clientId)) {
      throw const FormatException('Invalid feedback workout route');
    }
    return _coaching(
      trainerUid,
      clientId,
    ).collection('workouts').doc(workoutId);
  }

  Future<bool> _feedbackGate(String actor, void Function() check) async {
    final snap = await _linkGet(
      _firestore.collection('syncAccess').doc(actor),
      actor,
      check,
    );
    if (snap.data()?['enabled'] != true) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    return snap.data()?['trainerFeedback'] == true;
  }

  TrainerFeedback _decodeFeedback(
    DocumentSnapshot<Map<String, dynamic>> snap,
    String trainerUid,
    String clientId,
    String workoutId,
  ) {
    final data = snap.data();
    const keys = {
      'schemaVersion',
      'trainerUid',
      'clientId',
      'workoutId',
      'exerciseId',
      'comment',
      'revision',
      'createdAt',
      'updatedAt',
    };
    if (data == null ||
        data.length != keys.length ||
        !data.keys.every(keys.contains) ||
        data['schemaVersion'] is! int ||
        data['schemaVersion'] != 1 ||
        data['trainerUid'] != trainerUid ||
        data['clientId'] != clientId ||
        data['workoutId'] != workoutId ||
        (data['exerciseId'] != null && data['exerciseId'] is! String) ||
        data['comment'] is! String ||
        data['revision'] is! int ||
        data['createdAt'] is! Timestamp ||
        data['updatedAt'] is! Timestamp) {
      throw const FormatException('Invalid feedback record');
    }
    final row = TrainerFeedback(
      trainerUid: trainerUid,
      clientId: clientId,
      workoutId: workoutId,
      exerciseId: data['exerciseId'] as String?,
      comment: data['comment'] as String,
      revision: data['revision'] as int,
      createdAt: (data['createdAt'] as Timestamp).toDate(),
      updatedAt: (data['updatedAt'] as Timestamp).toDate(),
    );
    if (row.key != snap.id) throw const FormatException('Wrong feedback key');
    return row;
  }

  WorkoutSession _feedbackSession(
    DocumentSnapshot<Map<String, dynamic>> snap,
    String trainerUid,
  ) {
    final current = _FirestoreWorkouts._decodeShared(snap, trainerUid);
    if (current == null || current.completedAt == null) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    return current;
  }

  Future<FeedbackBundle> _readFeedbackBundle(
    String actor,
    String trainerUid,
    String clientId,
    String workoutId,
    void Function() check,
  ) async {
    final doc = _feedbackWorkoutDoc(trainerUid, clientId, workoutId);
    final current = _feedbackSession(
      await _linkGet(doc, actor, check),
      trainerUid,
    );
    final feedback = await _linkedRows(
      doc.collection('trainerFeedback').orderBy(FieldPath.documentId),
      actor,
      check,
    );
    final entries = feedback
        .map((row) => _decodeFeedback(row, trainerUid, clientId, workoutId))
        .toList();
    // Never return a stale expanded workout after a concurrent revision,
    // tombstone, access change, or revoked capability during the read.
    final after = _feedbackSession(
      await _linkGet(doc, actor, check),
      trainerUid,
    );
    if (!equivalentWorkouts(current, after) ||
        !await _feedbackGate(actor, check)) {
      throw const FeedbackConflict();
    }
    _linkCheck(actor, check);
    return FeedbackBundle(after, entries);
  }

  @override
  Future<FeedbackBundle?> readTrainerFeedback(
    CoachingSubject subject,
    String workoutId,
    void Function() check,
  ) => _call(() async {
    final actor = subject.trainerUid;
    if (!await _feedbackGate(actor, check)) return null;
    return _readFeedbackBundle(
      actor,
      actor,
      subject.clientId,
      workoutId,
      check,
    );
  });

  @override
  Future<FeedbackBundle?> readClientFeedback(
    String clientUid,
    CoachingMembership membership,
    String workoutId,
    void Function() check,
  ) => _call(() async {
    if (!await _feedbackGate(clientUid, check)) return null;
    final revoked = await _currentMember(clientUid, membership, check);
    final bundle = await _readFeedbackBundle(
      clientUid,
      membership.trainerUid,
      membership.clientId,
      workoutId,
      check,
    );
    if (await _currentMember(clientUid, membership, check) != revoked) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    _linkCheck(clientUid, check);
    return bundle;
  });

  @override
  Future<TrainerFeedback> saveTrainerFeedback(
    CoachingSubject subject,
    String workoutId,
    String? exerciseId,
    String comment, {
    required TrainerFeedback? expected,
    required void Function() check,
  }) => _call(() async {
    final actor = subject.trainerUid;
    if (!validFeedbackComment(comment) ||
        (expected == null && comment.isEmpty)) {
      throw const FormatException('Invalid feedback comment');
    }
    if (expected != null &&
        (expected.trainerUid != actor ||
            expected.clientId != subject.clientId ||
            expected.workoutId != workoutId ||
            expected.exerciseId != exerciseId)) {
      throw const FeedbackConflict();
    }
    if (!await _feedbackGate(actor, check)) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    final workout = _feedbackWorkoutDoc(actor, subject.clientId, workoutId);
    final doc = workout
        .collection('trainerFeedback')
        .doc(feedbackTargetKey(exerciseId));
    final outcome = await _firestore.runTransaction((tx) async {
      _linkCheck(actor, check);
      final current = _FirestoreWorkouts._decodeShared(
        await tx.get(workout),
        actor,
      );
      if (current == null || current.completedAt == null) {
        return _FeedbackWriteOutcome.denied;
      }
      if (exerciseId != null &&
          !current.exercises.any((e) => e.exerciseId == exerciseId)) {
        return _FeedbackWriteOutcome.conflict;
      }
      final snap = await tx.get(doc);
      _linkCheck(actor, check);
      final old = snap.exists
          ? _decodeFeedback(snap, actor, subject.clientId, workoutId)
          : null;
      // The exact desired text already exists: a lost acknowledgement is
      // harmless. Do not write an additional revision or replace other text.
      if (old != null && old.comment == comment) {
        return _FeedbackWriteOutcome.accepted;
      }
      if (expected == null
          ? old != null
          : old == null || !old.sameRevision(expected)) {
        return _FeedbackWriteOutcome.conflict;
      }
      tx.set(doc, {
        'schemaVersion': 1,
        'trainerUid': actor,
        'clientId': subject.clientId,
        'workoutId': workoutId,
        'exerciseId': exerciseId,
        'comment': comment,
        'revision': (old?.revision ?? 0) + 1,
        'createdAt': old == null
            ? FieldValue.serverTimestamp()
            : snap.data()!['createdAt'],
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return _FeedbackWriteOutcome.accepted;
    }, timeout: _deadline);
    _linkCheck(actor, check);
    // Web transactions cross a JS boundary that erases Dart exception types.
    // Return read-only outcomes from the callback and raise typed failures here.
    if (outcome == _FeedbackWriteOutcome.denied) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    if (outcome == _FeedbackWriteOutcome.conflict) {
      throw const FeedbackConflict();
    }
    final confirmed = _decodeFeedback(
      await _linkGet(doc, actor, check),
      actor,
      subject.clientId,
      workoutId,
    );
    if (confirmed.comment != comment) throw const FeedbackConflict();
    return confirmed;
  });

  @override
  Future<CoachingMembership> claimInvitation(
    String clientUid,
    CoachingInvitation invitation,
    void Function() check,
  ) => _call(() async {
    if (invitation.trainerUid == clientUid) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    final memberDoc = _memberships(clientUid).doc(invitation.token);
    // If acknowledgement was lost, verify the existing exact receipt rather
    // than trying to consume a token a second time.
    await _firestore.runTransaction((tx) async {
      _linkCheck(clientUid, check);
      final previous = await tx.get(memberDoc);
      _linkCheck(clientUid, check);
      if (previous.exists) {
        final result = _readMembership(previous, clientUid);
        if (result.trainerUid != invitation.trainerUid ||
            result.clientId != invitation.clientId) {
          throw const BackendFailure(BackendFailureKind.access);
        }
        return;
      }
      final fresh = _readInvitation(await tx.get(_invite(invitation.token)));
      _linkCheck(clientUid, check);
      if (fresh.trainerUid != invitation.trainerUid ||
          fresh.clientId != invitation.clientId) {
        throw const BackendFailure(BackendFailureKind.access);
      }
      tx.update(_invite(invitation.token), {
        'state': 'claimed',
        'claimedUid': clientUid,
        'claimedAt': FieldValue.serverTimestamp(),
      });
      tx.update(_coaching(fresh.trainerUid, fresh.clientId), {
        'schemaVersion': 2,
        'state': 'linked',
        'linkedUid': clientUid,
        'inviteId': fresh.token,
        'linkedAt': FieldValue.serverTimestamp(),
        'revokedAt': null,
      });
      tx.set(memberDoc, {
        'schemaVersion': 1,
        'clientUid': clientUid,
        'trainerUid': fresh.trainerUid,
        'clientId': fresh.clientId,
        'inviteId': fresh.token,
        'linkedAt': FieldValue.serverTimestamp(),
      });
    }, timeout: _deadline);
    final member = _readMembership(
      await _linkGet(memberDoc, clientUid, check),
      clientUid,
    );
    if (member.trainerUid != invitation.trainerUid ||
        member.clientId != invitation.clientId) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    await _membershipState(clientUid, member, check);
    return member;
  });

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _linkedRows(
    Query<Map<String, dynamic>> query,
    String uid,
    void Function() check,
  ) async {
    final rows = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    DocumentSnapshot<Map<String, dynamic>>? cursor;
    while (true) {
      _linkCheck(uid, check);
      final page =
          await (cursor == null ? query : query.startAfterDocument(cursor))
              .limit(_pageSize)
              .get(_server);
      _linkCheck(uid, check);
      if (page.metadata.isFromCache || page.metadata.hasPendingWrites) {
        throw const BackendFailure(BackendFailureKind.network);
      }
      rows.addAll(page.docs);
      if (page.docs.length < _pageSize) return rows;
      cursor = page.docs.last;
    }
  }

  @override
  Future<List<CoachingMembership>> memberships(
    String uid,
    void Function() check,
  ) => _call(() async {
    final rows = await _linkedRows(
      _memberships(uid).orderBy('linkedAt', descending: true),
      uid,
      check,
    );
    return [for (final row in rows) _readMembership(row, uid)];
  });

  @override
  Future<bool> personalSharingEnabled(String uid, void Function() check) =>
      _call(() async {
        final access = await _linkGet(
          _firestore.collection('syncAccess').doc(uid),
          uid,
          check,
        );
        return access.data()?['enabled'] == true &&
            access.data()?['coachingLink'] == true &&
            access.data()?['personalWorkoutSharing'] == true;
      });

  DocumentReference<Map<String, dynamic>> _personalShareLabel(
    CoachingMembership membership,
  ) => _firestore
      .collection('users')
      .doc(membership.clientUid)
      .collection('personalShareLabels')
      .doc(membership.token);

  @override
  Future<List<PersonalShareTarget>> personalShareTargets(
    String uid,
    void Function() check,
  ) => _call(() async {
    final enabled = await personalSharingEnabled(uid, check);
    final targets = <PersonalShareTarget>[];
    for (final member in await memberships(uid, check)) {
      var canCreate = false;
      if (enabled) {
        try {
          canCreate = !await _membershipState(uid, member, check);
        } on BackendFailure catch (failure) {
          if (failure.kind != BackendFailureKind.access) rethrow;
        }
      }
      final label = await _linkGet(_personalShareLabel(member), uid, check);
      final data = label.data();
      final name = data?['label'];
      if (data != null &&
          (data['schemaVersion'] != 1 ||
              data['inviteId'] != member.token ||
              name is! String ||
              !ClientProfile.validText(name, 120))) {
        throw const FormatException('Invalid personal label');
      }
      targets.add(
        PersonalShareTarget(
          member,
          canCreate: canCreate,
          label: name as String?,
        ),
      );
    }
    _linkCheck(uid, check);
    return targets;
  });

  @override
  Future<void> namePersonalShareTarget(
    CoachingMembership membership,
    String label,
    void Function() check,
  ) => _call(() async {
    final uid = membership.clientUid;
    if (!ClientProfile.validText(label, 120)) {
      throw const FormatException('Invalid personal label');
    }
    _linkCheck(uid, check);
    await _personalShareLabel(membership).set({
      'schemaVersion': 1,
      'inviteId': membership.token,
      'label': label,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    final confirmed = await _linkGet(
      _personalShareLabel(membership),
      uid,
      check,
    );
    if (confirmed.data()?['label'] != label) {
      throw const BackendFailure(BackendFailureKind.access);
    }
  });

  CollectionReference<Map<String, dynamic>> _personalShareIndex(
    String trainer,
    String clientId,
  ) => _coaching(trainer, clientId).collection('personalWorkoutShares');

  DocumentReference<Map<String, dynamic>> _personalShareWorkout(
    String owner,
    String workoutId,
  ) => _firestore
      .collection('users')
      .doc(owner)
      .collection('workouts')
      .doc(workoutId);

  bool _matchesPersonalShare(
    Map<String, dynamic>? d,
    String owner,
    String trainer,
    String clientId,
    String token,
    String workoutId,
  ) =>
      d != null &&
      d.length == 7 &&
      d['schemaVersion'] == 1 &&
      d['ownerUid'] == owner &&
      d['trainerUid'] == trainer &&
      d['clientId'] == clientId &&
      d['inviteId'] == token &&
      d['workoutId'] == workoutId &&
      coachingTokenPattern.hasMatch(workoutId) &&
      d['createdAt'] is Timestamp;

  @override
  Future<Set<String>> sharedPersonalIds(
    CoachingMembership membership,
    void Function() check,
  ) => _call(() async {
    final uid = membership.clientUid;
    _linkCheck(uid, check);
    final ids = <String>{};
    final rows = await _linkedRows(
      _personalShareIndex(
        membership.trainerUid,
        membership.clientId,
      ).where('ownerUid', isEqualTo: uid).orderBy(FieldPath.documentId),
      uid,
      check,
    );
    for (final row in rows) {
      if (!_matchesPersonalShare(
        row.data(),
        uid,
        membership.trainerUid,
        membership.clientId,
        membership.token,
        row.id,
      )) {
        throw const FormatException('Invalid personal workout share');
      }
      ids.add(row.id);
    }
    _linkCheck(uid, check);
    return ids;
  });

  @override
  Future<void> setPersonalWorkoutShare(
    CoachingMembership membership,
    WorkoutSession expected,
    bool share,
    void Function() check,
  ) => _call(() async {
    final uid = membership.clientUid;
    final workoutId = expected.id;
    if (!coachingTokenPattern.hasMatch(workoutId) ||
        (share &&
            (!await personalSharingEnabled(uid, check) ||
                await _membershipState(uid, membership, check)))) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    final original = _personalShareWorkout(uid, workoutId);
    final grant = original
        .collection('trainerShares')
        .doc(membership.trainerUid);
    final index = _personalShareIndex(
      membership.trainerUid,
      membership.clientId,
    ).doc(workoutId);
    // Return a typed outcome rather than throwing user exceptions from the
    // FlutterFire Web transaction callback (which crosses a JS boundary).
    final ok = await _firestore.runTransaction((tx) async {
      _linkCheck(uid, check);
      final existing = await tx.get(grant);
      final counterpart = await tx.get(index);
      final workout = share ? await tx.get(original) : null;
      _linkCheck(uid, check);
      if (existing.exists != counterpart.exists) return false;
      if (existing.exists &&
          (!_matchesPersonalShare(
                existing.data(),
                uid,
                membership.trainerUid,
                membership.clientId,
                membership.token,
                workoutId,
              ) ||
              !_matchesPersonalShare(
                counterpart.data(),
                uid,
                membership.trainerUid,
                membership.clientId,
                membership.token,
                workoutId,
              ) ||
              existing.data()?['createdAt'] !=
                  counterpart.data()?['createdAt'])) {
        return false;
      }
      if (share) {
        final actual = workout == null
            ? null
            : _FirestoreWorkouts._decodeShared(workout, uid);
        if (actual == null || !equivalentWorkouts(actual, expected)) {
          return false;
        }
      }
      if (existing.exists == share) return true;
      if (share) {
        final fields = <String, Object?>{
          'schemaVersion': 1,
          'ownerUid': uid,
          'workoutId': workoutId,
          'trainerUid': membership.trainerUid,
          'clientId': membership.clientId,
          'inviteId': membership.token,
          'createdAt': FieldValue.serverTimestamp(),
        };
        tx.set(grant, fields);
        tx.set(index, fields);
      } else {
        tx.delete(grant);
        tx.delete(index);
      }
      return true;
    }, timeout: _deadline);
    _linkCheck(uid, check);
    if (!ok) throw const BackendFailure(BackendFailureKind.access);
    // Verify the exact paired state after a successful transaction. On a
    // lost response the next deliberate request is idempotent.
    final confirmed = await _linkGet(grant, uid, check);
    if (confirmed.exists != share ||
        (share &&
            !_matchesPersonalShare(
              confirmed.data(),
              uid,
              membership.trainerUid,
              membership.clientId,
              membership.token,
              workoutId,
            ))) {
      throw const BackendFailure(BackendFailureKind.access);
    }
  });

  @override
  Future<List<SharedPersonalWorkout>> readSharedPersonalWorkouts(
    CoachingSubject subject,
    void Function() check,
  ) => _call(() async {
    final trainer = subject.trainerUid;
    if (!await personalSharingEnabled(trainer, check)) return [];
    final subjectDoc = _coaching(trainer, subject.clientId);
    final first = (await _linkGet(subjectDoc, trainer, check)).data();
    if (first?['state'] != 'linked' ||
        !_validLinkedSubject(first, trainer, subject.clientId)) {
      return [];
    }
    final uid = first!['linkedUid'] as String;
    final token = first['inviteId'] as String;
    final rows = await _linkedRows(
      _personalShareIndex(
        trainer,
        subject.clientId,
      ).orderBy(FieldPath.documentId),
      trainer,
      check,
    );
    final results = <SharedPersonalWorkout>[];
    for (var start = 0; start < rows.length; start += 6) {
      final batch = rows.skip(start).take(6);
      final decodedRows = await Future.wait(
        batch.map((row) async {
          if (!_matchesPersonalShare(
            row.data(),
            uid,
            trainer,
            subject.clientId,
            token,
            row.id,
          )) {
            throw const FormatException('Invalid personal workout share');
          }
          final personal = await _linkGet(
            _personalShareWorkout(uid, row.id),
            trainer,
            check,
          );
          if (_FirestoreWorkouts._isSharedDeleted(personal, uid)) return null;
          final decoded = _FirestoreWorkouts._decodeShared(personal, uid);
          if (decoded == null) {
            throw const FormatException('Invalid shared personal workout');
          }
          return SharedPersonalWorkout(uid, decoded);
        }),
      );
      results.addAll(decodedRows.whereType<SharedPersonalWorkout>());
    }
    // Re-read the grant index before displaying. Withdrawal or a newer
    // sharing choice during pagination invalidates this entire presentation.
    final finalRows = await _linkedRows(
      _personalShareIndex(
        trainer,
        subject.clientId,
      ).orderBy(FieldPath.documentId),
      trainer,
      check,
    );
    if (finalRows.length != rows.length ||
        rows.indexed.any(
          (item) =>
              item.$2.id != finalRows[item.$1].id ||
              item.$2.data()['createdAt'] !=
                  finalRows[item.$1].data()['createdAt'],
        )) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    final after = (await _linkGet(subjectDoc, trainer, check)).data();
    if (after?['state'] != 'linked' ||
        after?['linkedUid'] != uid ||
        after?['inviteId'] != token ||
        !await personalSharingEnabled(trainer, check)) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    _linkCheck(trainer, check);
    return results;
  });

  @override
  Future<SharedCoachingHistory> sharedHistory(
    String uid,
    CoachingMembership membership,
    void Function() check,
  ) => _call(() async {
    final initial = await _membershipState(uid, membership, check);
    final subject = _coaching(membership.trainerUid, membership.clientId);
    final workouts = <WorkoutSession>[];
    final health = <HealthRecord>[];
    int invalid = 0;
    for (final doc in await _linkedRows(
      subject.collection('workouts').orderBy('completedAtMs', descending: true),
      uid,
      check,
    )) {
      if (_FirestoreWorkouts._isSharedDeleted(doc, membership.trainerUid)) {
        continue;
      }
      final decoded = _FirestoreWorkouts._decodeShared(
        doc,
        membership.trainerUid,
      );
      if (decoded == null) {
        invalid++;
      } else {
        workouts.add(decoded);
      }
    }
    final gate = await _linkGet(
      _firestore.collection('syncAccess').doc(uid),
      uid,
      check,
    );
    final healthAvailable = gate.data()?['healthRecords'] == true;
    if (healthAvailable) {
      for (final doc in await _linkedRows(
        subject.collection('healthRecords').orderBy('date', descending: true),
        uid,
        check,
      )) {
        final decoded = _FirestoreWorkouts._decodeSharedHealth(
          doc,
          membership.trainerUid,
        );
        if (decoded == null) {
          invalid++;
        } else {
          health.add(decoded);
        }
      }
    }
    final revoked = await _membershipState(uid, membership, check);
    if (revoked != initial) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    return (
      membership: membership,
      revoked: revoked,
      workouts: List<WorkoutSession>.unmodifiable(workouts),
      measurements: List<HealthRecord>.unmodifiable(health),
      healthAvailable: healthAvailable,
      unreadableRecords: invalid,
    );
  });

  @override
  Future<void> revokeCoaching(
    String uid,
    CoachingMembership membership,
    void Function() check,
  ) => _call(() async {
    if (await _membershipState(uid, membership, check)) return;
    await _firestore.runTransaction((tx) async {
      _linkCheck(uid, check);
      final doc = _coaching(membership.trainerUid, membership.clientId);
      final snap = await tx.get(doc);
      _linkCheck(uid, check);
      final d = snap.data();
      if (!_validLinkedSubject(d, membership.trainerUid, membership.clientId) ||
          d?['linkedUid'] != uid ||
          d?['inviteId'] != membership.token) {
        throw const BackendFailure(BackendFailureKind.access);
      }
      if (d?['state'] == 'revoked') return;
      tx.update(doc, {
        'state': 'revoked',
        'revokedAt': FieldValue.serverTimestamp(),
      });
    }, timeout: _deadline);
    if (!await _membershipState(uid, membership, check)) {
      throw const BackendFailure(BackendFailureKind.access);
    }
  });

  @override
  Future<RegistrationResult> createAccount(
    String email,
    String password,
  ) async {
    // Registration is allowed only from a signed-out state. An existing
    // session must never be replaced by a form that belongs to another user.
    // The creation future can change authentication state. Unlike an
    // ordinary read, never time it out and release the transition barrier
    // while the actual Firebase operation may still be running.
    final uid = await _call(() async {
      if (_auth.currentUser != null) {
        throw const BackendFailure(BackendFailureKind.session);
      }
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      final created = credential.user;
      if (created == null || _auth.currentUser?.uid != created.uid) {
        throw const BackendFailure(BackendFailureKind.session);
      }
      return created.uid;
    }, bounded: false);
    var sent = false;
    try {
      await _call(() => _user(uid).sendEmailVerification());
      sent = true;
    } on BackendFailure {
      // Auth creation succeeded. Do not retry creation or pretend the
      // email was sent; the unverified Profile offers a deliberate resend.
    }
    return (uid: uid, verificationSent: sent);
  }

  @override
  Future<void> signIn(String email, String password) => _call(() async {
    await _auth.signInWithEmailAndPassword(email: email, password: password);
  });

  @override
  Future<void> signOut() => _call(_auth.signOut);

  @override
  Future<void> resetPassword(String email) =>
      _call(() => _auth.sendPasswordResetEmail(email: email));

  @override
  Future<void> sendVerification() => _call(() async {
    final user = _auth.currentUser;
    if (user == null) throw const BackendFailure(BackendFailureKind.session);
    await user.sendEmailVerification();
  });
}

class _FirestoreWorkouts
    implements RemoteWorkouts, RemoteHealthRecords, RemoteWorkoutEdits {
  _FirestoreWorkouts(this._firestore, {this.subject});

  final FirebaseFirestore _firestore;

  final CoachingSubject? subject;

  DocumentReference<Map<String, dynamic>> _owner(String uid) {
    final coaching = subject;
    if (coaching == null) return _firestore.collection('users').doc(uid);
    if (uid != coaching.trainerUid) {
      throw const BackendFailure(BackendFailureKind.access);
    }
    return _firestore
        .collection('trainerProfiles')
        .doc(uid)
        .collection('coachingSubjects')
        .doc(coaching.clientId);
  }

  CollectionReference<Map<String, dynamic>> _collection(String uid) =>
      _owner(uid).collection('workouts');

  @override
  Future<WorkoutPage> page(String uid, Object? cursor, void Function() check) =>
      _call(() async {
        check();
        // Firestore appends __name__ in the same descending direction, and
        // FlutterFire's document cursor explicitly includes that tie-breaker.
        Query<Map<String, dynamic>> query = _collection(uid)
            .orderBy('completedAtMs', descending: true)
            .limit(_pageSize);
        if (cursor != null) {
          query = query.startAfterDocument(cursor as DocumentSnapshot);
        }
        final result = await query.get(_server);
        check();
        if (result.metadata.isFromCache || result.metadata.hasPendingWrites) {
          throw const BackendFailure(BackendFailureKind.network);
        }
        return (
          workouts: [
            for (final doc in result.docs)
              (
                id: doc.id,
                session: _decode(doc, uid),
                deleted: _isDeleted(doc, uid),
              ),
          ],
          next: result.docs.length == _pageSize ? result.docs.last : null,
        );
      });

  @override
  Future<UploadResult> upload(
    String uid,
    WorkoutSession session,
    Map<String, Object?> content,
    void Function() check,
  ) => _call(() async {
    check();
    final doc = _collection(uid).doc(session.id);
    return _firestore.runTransaction((transaction) async {
      check();
      final existing = await transaction.get(doc);
      check();
      if (!existing.exists) {
        final version = content['schemaVersion'];
        if (version == fractionalWorkoutSchema ||
            version == advancedWorkoutSchema) {
          // A server-side opt-in is deliberately separate from admission.
          // Read it in this transaction before writing, so revocation retries
          // safely. Integer workouts and existing confirmations do not need it.
          final admission = await transaction.get(
            _firestore.collection('syncAccess').doc(uid),
          );
          check();
          if (admission.data()?['enabled'] != true) {
            throw const BackendFailure(BackendFailureKind.access);
          }
          // Schema 3 can carry fractional reps as well as advanced fields.
          // Require both gates conservatively rather than bypassing v2 rollout.
          if (admission.data()?['fractionalRepetitions'] != true ||
              (version == advancedWorkoutSchema &&
                  admission.data()?['advancedMeasurements'] != true)) {
            return UploadResult.deferredSchema;
          }
        }
        transaction.set(doc, {
          ...content,
          'serverCreatedAt': FieldValue.serverTimestamp(),
        });
        return UploadResult.confirmed;
      }
      if (_isDeleted(existing, uid)) return UploadResult.deleted;
      final remote = _decode(existing, uid);
      if (remote == null) return UploadResult.invalidRemote;
      return equivalentWorkouts(session, remote)
          ? UploadResult.confirmed
          : UploadResult.conflict;
    }, timeout: _deadline);
  });

  @override
  Future<DeletionResult> deleteWorkout(
    String uid,
    WorkoutSession session,
    void Function() check,
  ) => _call(() async {
    check();
    final doc = _collection(uid).doc(session.id);
    return _firestore.runTransaction((transaction) async {
      check();
      final existing = await transaction.get(doc);
      check();
      // Existing markers remain authoritative when creation is paused.
      if (_isDeleted(existing, uid)) return DeletionResult.confirmed;
      if (existing.exists) {
        final remote = _decode(existing, uid);
        if (remote == null || !equivalentWorkouts(session, remote)) {
          return DeletionResult.conflict;
        }
      }
      final admission = await transaction.get(
        _firestore.collection('syncAccess').doc(uid),
      );
      check();
      if (admission.data()?['enabled'] != true) {
        throw const BackendFailure(BackendFailureKind.access);
      }
      if (admission.data()?['workoutDeletion'] != true) {
        return DeletionResult.deferred;
      }
      transaction.set(doc, {
        ...encodeDeletedWorkout(session, uid),
        'serverDeletedAt': FieldValue.serverTimestamp(),
      });
      return DeletionResult.confirmed;
    }, timeout: _deadline);
  });

  @override
  Future<EditResult> editWorkout(
    String uid,
    WorkoutSession base,
    WorkoutSession revised, {
    required bool allowCreate,
    required void Function() check,
  }) => _call(() async {
    check();
    if (!equivalentWorkouts(revisedWorkout(base, revised), revised) ||
        (allowCreate && base.editRevision != 0)) {
      throw const FormatException('Invalid completed edit transaction');
    }
    final content = encodeWorkout(revised, uid);
    final doc = _collection(uid).doc(base.id);
    return _firestore.runTransaction((transaction) async {
      check();
      final existing = await transaction.get(doc);
      check();
      if (_isDeleted(existing, uid)) {
        return (kind: EditResultKind.deleted, remote: null);
      }
      final remote = _decode(existing, uid);
      // A repeated exact edit is acknowledged without requiring a currently
      // enabled write flag. A different same-revision winner is a conflict.
      if (remote != null && equivalentWorkouts(remote, revised)) {
        return (kind: EditResultKind.confirmed, remote: remote);
      }
      if (existing.exists
          ? remote == null || !equivalentWorkouts(remote, base)
          : !allowCreate) {
        return (kind: EditResultKind.conflict, remote: remote);
      }
      final admission = await transaction.get(
        _firestore.collection('syncAccess').doc(uid),
      );
      check();
      final gates = admission.data();
      if (gates?['enabled'] != true) {
        throw const BackendFailure(BackendFailureKind.access);
      }
      final currentVersion = (content['current'] as Map)['schemaVersion'];
      final originalVersion = (content['original'] as Map)['schemaVersion'];
      bool allowed(Object? version) =>
          version == integerWorkoutSchema ||
          ((version == fractionalWorkoutSchema ||
                  version == advancedWorkoutSchema) &&
              gates?['fractionalRepetitions'] == true &&
              (version != advancedWorkoutSchema ||
                  gates?['advancedMeasurements'] == true));
      if (gates?['workoutEditing'] != true ||
          !allowed(currentVersion) ||
          (!existing.exists && !allowed(originalVersion))) {
        return (kind: EditResultKind.deferred, remote: null);
      }
      check();
      transaction.set(doc, {
        ...content,
        'serverCreatedAt': existing.exists
            ? existing.data()!['serverCreatedAt']
            : FieldValue.serverTimestamp(),
        'serverEditedAt': FieldValue.serverTimestamp(),
      });
      return (kind: EditResultKind.confirmed, remote: revised);
    }, timeout: _deadline);
  });

  bool _isDeleted(DocumentSnapshot<Map<String, dynamic>> doc, String uid) =>
      _isSharedDeleted(doc, uid);
  static bool _isSharedDeleted(
    DocumentSnapshot<Map<String, dynamic>> doc,
    String uid,
  ) {
    final fields = <String, Object?>{...?doc.data()};
    if (fields.remove('serverDeletedAt') is! Timestamp) return false;
    return validDeletedWorkout(fields, uid: uid, id: doc.id);
  }

  CollectionReference<Map<String, dynamic>> _health(String uid) =>
      _owner(uid).collection('healthRecords');

  @override
  Future<bool> healthCapability(String uid, void Function() check) =>
      _call(() async {
        check();
        final admission = await _firestore
            .collection('syncAccess')
            .doc(uid)
            .get(_server);
        check();
        if (admission.metadata.isFromCache ||
            admission.metadata.hasPendingWrites) {
          throw const BackendFailure(BackendFailureKind.network);
        }
        if (admission.data()?['enabled'] != true) {
          throw const BackendFailure(BackendFailureKind.access);
        }
        return admission.data()?['healthRecords'] == true;
      });

  @override
  Future<HealthPage> healthPage(
    String uid,
    Object? cursor,
    void Function() check,
  ) => _call(() async {
    check();
    Query<Map<String, dynamic>> query = _health(uid)
        .orderBy('date', descending: true)
        .limit(_pageSize);
    if (cursor != null) {
      query = query.startAfterDocument(cursor as DocumentSnapshot);
    }
    final result = await query.get(_server);
    check();
    if (result.metadata.isFromCache || result.metadata.hasPendingWrites) {
      throw const BackendFailure(BackendFailureKind.network);
    }
    return (
      records: [
        for (final doc in result.docs)
          (id: doc.id, record: _decodeHealth(doc, uid)),
      ],
      next: result.docs.length == _pageSize ? result.docs.last : null,
    );
  });

  @override
  Future<UploadResult> uploadHealth(
    String uid,
    HealthRecord record,
    void Function() check,
  ) => _call(() async {
    check();
    final doc = _health(uid).doc(record.id);
    return _firestore.runTransaction((transaction) async {
      check();
      final admission = await transaction.get(
        _firestore.collection('syncAccess').doc(uid),
      );
      check();
      if (admission.data()?['enabled'] != true) {
        throw const BackendFailure(BackendFailureKind.access);
      }
      if (admission.data()?['healthRecords'] != true) {
        return UploadResult.deferredSchema;
      }
      final existing = await transaction.get(doc);
      check();
      if (!existing.exists) {
        transaction.set(doc, {
          ...record.toWire(uid),
          'serverCreatedAt': FieldValue.serverTimestamp(),
        });
        return UploadResult.confirmed;
      }
      final remote = _decodeHealth(existing, uid);
      if (remote == null) return UploadResult.invalidRemote;
      return remote.equivalent(record)
          ? UploadResult.confirmed
          : UploadResult.conflict;
    }, timeout: _deadline);
  });

  HealthRecord? _decodeHealth(
    DocumentSnapshot<Map<String, dynamic>> doc,
    String uid,
  ) => _decodeSharedHealth(doc, uid);
  static HealthRecord? _decodeSharedHealth(
    DocumentSnapshot<Map<String, dynamic>> doc,
    String uid,
  ) {
    try {
      final fields = <String, Object?>{...?doc.data()};
      if (fields.remove('serverCreatedAt') is! Timestamp) return null;
      return HealthRecord.fromWire(fields, uid, doc.id);
    } on FormatException {
      return null;
    }
  }

  WorkoutSession? _decode(
    DocumentSnapshot<Map<String, dynamic>> doc,
    String uid,
  ) => _decodeShared(doc, uid);
  static WorkoutSession? _decodeShared(
    DocumentSnapshot<Map<String, dynamic>> doc,
    String uid,
  ) {
    try {
      final fields = <String, Object?>{...?doc.data()};
      if (fields.remove('serverCreatedAt') is! Timestamp) return null;
      if (fields['schemaVersion'] == editedWorkoutSchema &&
          fields.remove('serverEditedAt') is! Timestamp) {
        return null;
      }
      if (fields['schemaVersion'] == linkedWorkoutSchema) {
        final validationId = fields.remove('validationId');
        if (validationId is! String ||
            !RegExp(r'^[0-9a-f]{32}$').hasMatch(validationId)) {
          return null;
        }
        final subject = doc.reference.parent.parent;
        if (subject == null ||
            subject.parent.id != 'coachingSubjects' ||
            subject.parent.parent?.id != uid) {
          return null;
        }
        return decodeLinkedWorkout(
          fields,
          uid: uid,
          clientId: subject.id,
          id: doc.id,
        );
      }
      return decodeWorkout(fields, uid: uid, id: doc.id);
    } catch (_) {
      return null;
    }
  }
}

enum _FeedbackWriteOutcome { accepted, conflict, denied }

Future<T> _call<T>(Future<T> Function() action, {bool bounded = true}) async {
  try {
    final pending = action();
    return await (bounded ? pending.timeout(_deadline) : pending);
  } on TimeoutException {
    throw const BackendFailure(BackendFailureKind.network);
  } on FirebaseException catch (error) {
    throw BackendFailure(switch (error.code) {
      'permission-denied' => BackendFailureKind.access,
      'user-disabled' ||
      'user-not-found' ||
      'invalid-user-token' ||
      'user-token-expired' ||
      'unauthenticated' => BackendFailureKind.session,
      'network-request-failed' ||
      'unavailable' ||
      'deadline-exceeded' ||
      'aborted' => BackendFailureKind.network,
      _ => BackendFailureKind.other,
    });
  }
}
