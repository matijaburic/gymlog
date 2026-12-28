import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../core/backend.dart';
import '../workout/workout_session.dart';
import '../health/health_record.dart';
import '../health/health_sync.dart';
import '../trainer/trainer_roster.dart';
import '../trainer/coaching_subject.dart';
import '../profile/registration_role.dart';
import 'sync_backend.dart';
import 'workout_wire.dart';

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
        AccountRegistrationSource {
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
        // Old readers must fail closed after a future client account link.
        if (!_validUnlinkedSubject(existing, trainerUid, clientId)) {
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

  bool _isDeleted(DocumentSnapshot<Map<String, dynamic>> doc, String uid) {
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
  ) {
    try {
      final fields = <String, Object?>{...?doc.data()};
      if (fields.remove('serverCreatedAt') is! Timestamp) return null;
      if (fields['schemaVersion'] == editedWorkoutSchema &&
          fields.remove('serverEditedAt') is! Timestamp) {
        return null;
      }
      return decodeWorkout(fields, uid: uid, id: doc.id);
    } catch (_) {
      return null;
    }
  }
}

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
