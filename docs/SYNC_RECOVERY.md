# Phase 4 synchronization and recovery

Phase 4A was verified using synthetic data. The default `GYMLOG_BACKEND=local`
needs no Firebase project and does not initialize Firebase. The Firebase
Emulator Suite uses `demo-gymlog`. An explicitly selected backend with invalid
configuration shows an error and does not open another environment's history.

## Storage and account lifecycle

Android uses SQLite in `noBackupFilesDir/workouts.db`. Web uses
`gymlog-workouts` on the existing browser origin and profile. Schema version 2
copies the original session payloads, IDs, timestamps, and single draft slot
and revision into `local-only` in the upgrade transaction. Raw editor
strings, ordered sets and compact slot metadata remain in their original
payloads. Migration errors roll back rather than resetting storage. The
browser closes connections on a version change. The merged fractional repetition
feature introduces schema version 3 as a reader barrier: upgrading
version 2 changes only metadata, without touching payloads, revisions, IDs,
scopes or admission data. Direct version 1 upgrades perform the same scoped
copy transaction. SQLite downgrade and old IndexedDB open requests fail
closed. Close other GymLog tabs if
an upgrade is blocked and reload a tab that runs the older application.

Each authenticated scope uses a tuple of backend mode, Firebase project ID
and immutable Firebase UID. Each scope has its own draft and revision,
completed records, sync states and last confirmed admission. Theme
preferences stay device-local. Local-only workouts remain available through
**Profil → Nastavi lokalno** when signed out of a configured backend.
The default local build opens local-only directly. Local-only records are
never queued for account upload. Any future ownership adoption requires
a separate owner-approved procedure. A shared device or browser profile
can expose local-only data, so use operating-system and browser profile access
controls.

Firebase Auth manages persisted login. Sign-in requires connectivity. Sync
requires a verified email token and an enabled `/syncAccess/{uid}` document.
With an existing verified identity and last confirmed admission, the account
can continue editing when its authorization check encounters a network
failure. Foregrounding and explicit refresh recheck authentication and pilot
access. A definitive access failure stops sync, closes the active workout
scope, and preserves committed local data. A remote access failure also clears
cached admission before another check. During voluntary sign-in and sign-out, GymLog pauses new editor operations
for the current scope across routes, then drains the accepted local writes.
If saving fails, cancel and retry from Trening, or explicitly discard the
unsaved changes. Cancellation or an authentication failure releases the
editor pause and preserves the draft in memory. Authentication does not
wait on remote synchronization.

An offline device cannot immediately observe remote revocation. Firebase ID
tokens typically last an hour. Revoking the admission document stops future
authorized Firestore operations. An operation that already committed stays
committed, and an administrator cannot use this mechanism to erase an offline
device's local files.
[Firebase session behavior](https://firebase.google.com/docs/auth/admin/manage-sessions).

### Configured APK startup recovery

Configured APK +6 passed build/signature checks but the owner observed
`Sinkronizacija nije konfigurirana` before local history could be opened.
The pinned native Firestore platform uses `Firebase.app()` to construct its
initial delegate, even for an explicitly named app. Without native config
there is no default app. The pending fix initializes the default with the
same validated options before accessing Firestore, retaining the existing
named Firebase app and account scopes. Never clear storage or uninstall on
this screen. After an approved matching-signer upgrade, open Profil →
Nastavi lokalno while signed out and verify existing history and draft
retention. If initialization fails, open only the permanent `local-only`
namespace automatically, with a Croatian warning that history is local-only
and new workouts stay on this device. No account UID, cached admission,
account store, or synchronization is activated. Existing local history and
draft remain usable while all account-scoped data stays closed. If Firebase
initializes successfully but identity is still unknown or authorization
fails, the existing account gate remains closed; never use cached admission
to bypass it. Reopening the app retries normal initialization. No cloud flag,
rule or storage changes are required for this fix.

## Sync and recovery semantics

Finishing an account workout atomically inserts its immutable payload,
marks it pending, clears the matching draft and increments the draft revision.
Downloads leave the draft and revision alone. The Firestore SDK uses
nonpersistent caching. Reconciliation reads use the server and explicitly
reject cached or pending snapshots as confirmation.

Upload compares a strict versioned envelope in a Firestore transaction at
`/users/{uid}/workouts/{sessionId}`. An absent document is created once.
Equivalent content with the same ID confirms a prior write, including a retry
after server commit and before local acknowledgment. A conflicting remote
document stays intact while the local original keeps a conflict status and is
excluded from prefill. Invalid or oversized local workouts remain in history
and show a failed sync status. Invalid remote payloads are rejected before
entering history and show incomplete recovery. Existing valid local records
remain available. Ordered set values, explicit zeros and nulls are preserved.
Active drafts and compact inputs never enter the remote envelope.

An account activation starts reconciliation. Local completion triggers upload.
Foregrounding and entering history can reconcile again after a 30-second
cooldown. Profile allows deliberate refresh. While foregrounded, transient
failures retry with jitter and backoff from about 2 seconds to 60 seconds.
Schema rejection, conflict and authorization denial do not create retry
loops. Every transaction callback checks its captured account and the stored
acknowledgment uses the same original scope. A write already sent may complete
on its original account path. A later sign-in for that same account can
reconcile it by ID.

Recovery uses server-backed pages of up to 50 documents in the account's
workouts subcollection. It orders by `completedAtMs` descending, then document
ID descending using Firestore's default same-direction `__name__` tie-breaker
and FlutterFire's document cursor. The single-field completion-time index
supports this ordering. The index configuration exempts `exercises` and
`notes`. Validate this exact query on the real configured backend during
Phase 4B because the emulator does not prove production index behavior.
A full bounded pass can recover a workout uploaded late with an older
completion date. It costs reads proportional to the account history and has
no realtime listener. A future strategy may use a server-timestamp cursor
if measured usage warrants it.
[Firestore indexes](https://firebase.google.com/docs/firestore/query-data/index-overview).
[Document cursors](https://firebase.google.com/docs/firestore/query-data/query-cursors).

Firestore Rules version 2 denies unscoped paths and collection groups.
It admits verified owners for bounded queries and validated creates only.
Clients cannot grant admission, edit completed workouts or delete them.
The rules enforce top-level fields, timestamp types and order, ownership,
limits and the server timestamp. Rules cannot recursively validate arbitrary
nested arrays and maps. Application validation enforces exact nested
fields, a maximum of 50 exercises and 250 total sets, bounded note and label
lengths, and a 512 KiB serialized budget. An admitted malicious client may
still store malformed nested data in its own account. The application rejects
it safely. The rules test and Dart validation test exercise this boundary.
[Firestore field validation](https://firebase.google.com/docs/firestore/security/rules-fields).

## Phase 5 advanced measurement compatibility (proposed, issue #24)

The advanced measurement foundation adds optional per-set rest seconds,
cadence RPM, jump height cm, box height cm, kettle count (1 or 2), carry
laterality, carry position, and optional per-set notes (including notes-only mobility). Existing weightKg on all carries remains the
total as entered; unknown count/position remains null. New metadata fields
are serialized only when actually recorded. All legacy set maps and v1/v2
wire payloads remain identical. Version 3 is canonical only when at least
one advanced field is present; v1/v2 cannot carry new fields. V3 validates
the original required fields and a strict allowlist of non-null advanced
fields, and supports both integer and fractional reps. Equipment metadata alone does
not turn an unmeasured set into a completed measurement; a recorded
non-blank note is valid for a notes-only entry. Decoder rejects
unknown/invalid wire records and existing valid local rows remain intact.

SQLite/IndexedDB schema version 4 is a non-destructive reader barrier;
versions 2 and 3 need no row changes, and version 1 still follows the
existing transactional scoped copy. Older readers cannot open the same
database. Preserve draft raw fields, revision, owner scope, pending and
confirmed bytes, all set fields and prefill, and cached admission.

V3 creation requires **both** administrator-only capabilities
`advancedMeasurements == true` **and** `fractionalRepetitions == true`
on the existing verified owner's admission document, because v3 supports
fractions and the server cannot recursively distinguish all nested
measurements. The transaction verifies these gates before new writes;
otherwise it defers exact advanced payload bytes and shows an explicit
Croatian pending message. V1 and v2 behavior and gates are unchanged.
Existing equivalent remote records can be acknowledged and recovered after
either feature flag is paused. Existing records remain immutable and
account-scoped. Old v1/v2 clients reject v3 as incomplete recovery, never
truncate or overwrite it. Upgraded readers repair rejected-without-payload
markers from the original documents.

Proposed Firestore rules and synthetic tests are version controlled but
must not be deployed without separate owner approval. Leave both flags
absent/false for rollout until all active clients are upgraded and actual
account recovery, signing backup and signed upgrade have been verified.
No real workout or body data, production settings, rules, flags, merge,
APK build or publication is authorized by implementation of this PR.

## Fractional repetition rollout

The fractional repetition code is merged in PR #16, **not a live Firebase
rule change**. Wire v1 remains integer-only and completely compatible
with existing rows. Wire v2 uses the same fields, owner path and stable
immutable session ID, with at least one actual fractional repetition. The
new decoder accepts canonical v1/v2 records and rejects malformed/unknown
versions; nested set validation remains in the client. Never round a
fraction or write it inside a v1 envelope.

The upload transaction first checks for an existing document. If equivalent,
it acknowledges it irrespective of the fractional feature flag. If a new
v2 document is needed, it also reads the server admission document inside
the transaction. A missing/false `fractionalRepetitions` capability defers the
write, preserving the original local payload with pending status and an
explicit history/profile notice. New integer uploads and recovery still
proceed. Revoked ordinary admission remains an access failure. The proposed
rules also require the administrator-only capability for v2 creation. Clients
cannot self-enable it, modify or delete existing workouts, or access another
account. Reads require normal verified-owner admission, even after the
fractional capability is paused.

Older clients only recognise v1. A v2 record on a different device is marked
invalid by their decoder and their existing recovery path exposes incomplete
history (not an integer-rounded copy); they cannot overwrite it because
writes are immutable creates. They can still log integer workouts, but cannot
fully restore or prefill fractional history. Treat old readers as unsupported
once v2 is enabled, do not mistake their partial history for a complete backup.
An upgraded reader repairs the old rejected-without-payload marker by
recovering the same original document. The v3 local schema blocks old same-device
or same-origin clients before they can read fractional local JSON.

**Staged acceptance; separate owner approvals required:**

1. Review/merge the fractional PR only when approved. Deploy the reviewed
   rules with the capability absent/false only after separate authorization;
   test existing authenticated v1 creates and recovery. Do not set the flag
   before the new rules are confirmed. No new paid resource.
2. Build the matching-signer Android upgrade (APK +6 or a subsequently
   approved higher version) and upgraded Web separately, only when authorized.
   Test integer history, draft revision, raw input, admission and themes across
   upgrade. Verify old Web tab receives version-change/VersionError and cannot
   save to schema 3. Do not uninstall or downgrade to try to recover.
3. Before any v2 write, check the account's active Android and Web readers
   are upgraded. With the capability disabled, enter a synthetic partial
   repetition (4.5) and an integer workout. Confirm fractional pending data
   survive restart, are clearly labelled, and integer sync is unaffected.
4. Only with explicit approval set `fractionalRepetitions: true` on the
   synthetic account's existing admin-managed admission document. Deliberate
   refresh uploads the original ID once. On a fresh upgraded second device
   recover both v1 and v2 workouts and verify each repetition, all-set prefill
   and actual progress. Test retries, offline restart, isolation, duplicate
   prevention and stale reader incomplete recovery with synthetic data.
5. Rollback/pause: set capability false (do not revoke normal admission
   unless required for security). Existing v2 history remains readable to
   upgraded readers, pending fractional workouts remain local, and new v1
   writes continue. Do not deploy the old reader, rewrite v2 to v1, delete
   the local database or downgrade its version. Fix forward.

The existing gate against real-data import is unchanged. The proposed code and
emulator tests use synthetic records only.

## Emulator setup

Use Flutter 3.50.4 with its bundled Dart, Node.js 24.12 or later and Java 21
for the pinned Firebase CLI 15.40.0. Use JDK 17 separately for the Android
Gradle toolchain. Install Android SDK Platform 36 and prepare a standard
Android emulator. An initial run downloads the official Firestore emulator
artifact. Run these commands from the repository root.

```sh
flutter pub get --enforce-lockfile
npm --prefix firebase-tests ci
npm --prefix firebase-tests test
```

The test command runs the Firestore Rules suite through `firebase emulators:exec`
against new emulator state. For app testing, start the emulators in another
terminal, then seed disposable accounts. The seed script only uses loopback
hosts and the demo project. All four accounts use `Synthetic-demo-123`.

```sh
npm --prefix firebase-tests run emulators
npm --prefix firebase-tests run seed
flutter run -d <android-emulator-id> --dart-define=GYMLOG_BACKEND=emulator
flutter run -d chrome --web-hostname=127.0.0.1 --web-port=3030 \
  --dart-define=GYMLOG_BACKEND=emulator
```

Auth listens on port 9099 and Firestore on port 8080. The browser uses
`127.0.0.1`, Android uses `10.0.2.2`, and an explicit
`GYMLOG_EMULATOR_HOST=127.0.0.1` override can be used with Android
`adb reverse` on both ports. Android emulator mode requires a debug build.
Only its debug manifest enables cleartext for those two loopback addresses.
The default release APK can be built with no Firebase setup.

## Acceptance using the application entry points

Record the build commit, devices, browser origin and account UID. Start with
an isolated synthetic emulator project and fresh app profiles. Use A
(`pilot-a@example.test`), B (`pilot-b@example.test`), an unapproved account and
an unverified account from the seed command.

1. In Android **Profil**, sign in as A. In **Trening**, select **Bench press**
   (`bench-press`), enter 60 kg and 12 and 8 in boxes 1 and 2, leave boxes 3
   and 4 empty, and finish. Check one local history entry. Check the exact
   account-scoped Firestore document at `users/{uid}/workouts/{sessionId}`
   and two ordered sets. Record the session and set IDs. Confirm
   **Sinkronizirano** in the app.
2. Open the Web app at the same emulator project from a fresh Chrome profile.
   Before signing in, verify there is no GymLog workout database. Sign in as A
   and wait for recovery. Check exactly one history entry and its original IDs.
   Start a draft and select Bench press. Check 60 kg, 12 and 8 in order, two
   empty remaining boxes and two newly generated set IDs in IndexedDB. Verify
   the draft is absent from Firestore. Repeat recovery on a fresh synthetic
   Android emulator when available.
3. Exercise a synthetic mixed-weight completed session with a fifth set,
   decimal values, zeros and extra measurements. For the extra measurements
   use a version 1 fixture with the original session map and set keys, or the
   domain regression fixture, because the editor displays retained measurements
   and does not offer entry for all of them. Check the full envelope and
   recovered history, and verify detailed prefill uses new set IDs.
4. Sign in once, take Android offline, finish a workout, force-stop and
   relaunch offline. Check local history, the pending count and the draft
   revision. Reconnect and verify one server document. On Web, repeat editing
   and completion after the app has loaded, then reload at the same origin
   once online. To rehearse an ambiguous acknowledgment, interrupt the app
   after a transaction commits and before the local acknowledgment if the
   target can reliably pause at that boundary. Retry and confirm one remote
   document and a confirmed local row. The Dart regression simulates a local
   acknowledgment write failure.
5. Sign out while an upload, page download or draft save is outstanding.
   Verify the editor waits only on the local save. Sign in as B and check
   no A history or prefill and no writes to B from the A operation. Sign back
   in as A and verify A's pending work remains. Finish a local-only workout
   and verify signing in as either user never uploads it. For cross-tab Web,
   keep a second tab on A and sign in as B in the first. Verify both tabs
   hide A and account-specific dialogs on the auth change.
6. Disable or remove A's emulator admission record via administration and
   refresh. Verify Firestore denies the next operation, GymLog hides A's data,
   and B's access is unaffected. Verify unapproved and unverified users cannot
   synchronize. Repeat a screen visit while locally offline to verify the app
   reports incomplete recovery instead of an empty remote history.

## Persistent signing and migration

The release configuration defaults to debug signing for synthetic data. The
persistent signing mode selects the persistent signing configuration directly.
It requires the four owner-supplied variables listed in the [README](../README.md#owner-controlled-apk-signing)
and an absolute existing keystore path outside the repository. No actual
keystore is needed to exercise input rejection. With Flutter and JDK 17,
run the following commands in a synthetic-only shell with signing variables
otherwise unset. The persistent commands must fail before producing an APK.

```sh
GYMLOG_ANDROID_SIGNING=persistent flutter build apk --release
GYMLOG_ANDROID_SIGNING=persistent \
  GYMLOG_KEYSTORE_PATH=/nonexistent/gymlog-synthetic.jks flutter build apk --release
```

After separate owner approval, compare the SHA-256 signer certificate
digests with `apksigner verify --print-certs` on both baseline and candidate.
Check the unchanged application ID `com.matijaburic.gymlog` and increasing
versionCode using `apkanalyzer manifest application-id` and
`apkanalyzer manifest version-code`. Use a matching owner-controlled
persistently signed Phase 3 baseline where possible. If the signer differs,
a clean synthetic installation requires separate approval. Never uninstall
an installation that contains real or unsynced workout data.

### Protected pilot workflow (signed update verified; other gates pending)

The owner approved a dedicated persistent pilot signer in the GitHub
`gymlog-android-signing` environment, restricted to `main` and requiring owner
review; both encrypted secret entries have been verified by the coordinator.
The independent owner-held recovery backup is still an unresolved gate. The
separate signed workflow uses the existing Gradle persistent mode, pins the
actions, avoids shared executable dependency caches from unsigned workflows,
validates any versionCode override, runs formatting, analysis and Flutter
tests, and removes its restricted temporary keystore on exit. Only
an APK whose public signer fingerprint matches the configured pilot signer
is uploaded. The fingerprint is public certificate metadata. The default signed APK contains no active Firebase configuration and uses
local-only storage. Artifacts in a public repository are not private delivery. This workflow does not publish or
deploy. Do not use the protected signing environment on a PR or fork.

The first two protected runs failed closed at certificate comparison.
The direct APK verification API introduced in PR #11 succeeded on
[run +3](https://github.com/matijaburic/gymlog/actions/runs/51845482081)
and [run +4](https://github.com/matijaburic/gymlog/actions/runs/51852899979).
Both passed formatting, static analysis and 48 Flutter tests. Independent
verification of the downloaded APKs confirmed the same approved public signer
and application ID, with versionCode 3 and 4 respectively. The owner confirmed
completed-workout retention after the in-place update on 2026-12-25
([issue evidence](https://github.com/matijaburic/gymlog/issues/7#issuecomment-8078068426)).
Draft and theme retention were not separately confirmed. These two builds
used the same schema; the legacy migration acceptance remains separate.

The workflow checks the protected PKCS12 public certificate before compilation,
against the same approved fingerprint used to verify the final APK. The
verification step uses Android's `ApkVerifier` API from the installed SDK
instead of parsing CLI output. It verifies the APK's signatures for its
declared supported API range, rejects multiple or rotated signers and hashes
the verified X.509 certificate bytes for comparison to the approved digest.
Only public signer count and SHA-256 metadata are logged. A failure at either checkpoint must stop artifact upload.
Never change the approved fingerprint merely to make a run pass.

For future signing changes, with owner approval of the protected job, run the signed workflow twice on `main`,
with the second versionCode strictly greater than the first (for example 3
and 4 for the current pubspec). Record the commit, job links, artifact digests,
actual matching signer fingerprints and application IDs before installing.
Use an isolated emulator if available and perform the synthetic integrity
checks below. A same-version-code or debug-to-pilot transition is not evidence
of a valid in-place upgrade. A two-build rehearsal on identical schema proves
signer/update continuity only; separately test Phase 3 to Phase 4 schema
migration using matching-signer baseline or an isolated debug rehearsal.
The actual live Firebase Android/Web recovery rehearsal remains separate.
Before real-data use or public production distribution, resolve independent
key backup and recovery and the data recovery gates. When moving the repo
from public to private, reassess GitHub environment and reviewer availability
under the owner's plan before changing visibility. Preserve the correct app
signing key if enrolling a sideloaded app into Google Play App Signing.

1. On the baseline at the approved commit, create a synthetic completed workout
   with sets in a known order, and an active draft with a partial raw weight
   string and a gap in its four repetition boxes. Switch to light theme.
   Force-stop and relaunch and record the saved state. Record original IDs
   and draft revision from the synthetic SQLite database where the build is
   debuggable, or use a paired debug migration rehearsal for those fields.
2. Install the candidate with `adb install -r candidate.apk`. Check the
   unchanged application ID and retained completed workout, raw draft inputs,
   compact slots and light theme. Verify that migrated data is local-only,
   that account sign-in leaves it intact, and that subsequently completed
   authenticated workouts retain their pending state across sign-out and
   process restart. Repeat force-stop/relaunch.
3. For Web, run the base build at the same scheme, host and port used for the
   candidate, in a disposable profile. Create the same completed session and
   draft and record the contents of the version 1 `draft` and `completed`
   IndexedDB stores. Replace the build at that origin and reload. Verify
   the upgraded `scoped-draft` retains the exact draft payload and revision
   under `local-only` and `scoped-completed` retains the exact completed
   payload and ID. Verify a signed-in scope has independent data.
4. In a separate synthetic profile, keep a version 1 IndexedDB connection
   open using devtools while the candidate attempts the upgrade. Check the
   blocked-upgrade message, close that connection, retry and confirm the exact
   records survive. For rollback, use a test-only build or database fixture
   that triggers an exception during the version transaction and verify the
   database version and legacy rows remain readable from the baseline.
5. Open two candidate tabs at the same origin and account. Edit or complete a
   draft in the first tab. From the second, attempt to save the previous revision
   and verify the stale message. Reload the second tab and check the committed
   draft or history. Repeat for local-only. Check that the same synthetic
   session ID in two separately prepared account scopes does not collide.

## Approved pilot backend and remaining verification gates

The owner authorized provisioning a dedicated Spark project on 2026-12-25.
A default Cloud Firestore Standard database in `eur3`, the reviewed rules,
workout index exemptions, email/password sign-in provider, and separate
Android/Web registration have been configured and checked in the console.
No pilot users, admission documents or workout records have been created.
Actual server queries, admission and cross-device restore remain unverified.
Firestore's region tells you where the database is located, while Firebase
products have their own processing locations. Spark quota and pricing may
change. Check current official limits and account for reads of dependent
admission documents. Billing, managed backup/PITR, Analytics, Cloud Storage
and server infrastructure are outside this phase.
[Firebase pricing and billing](https://firebase.google.com/docs/projects/billing/firebase-pricing-plans).
[Firestore locations](https://firebase.google.com/docs/firestore/locations).

After separate approval for provisioning, provider, accounts, rules/indexes
and client configuration, keep per-platform build inputs in owner-controlled
files outside the checkout. Use separate Android and Web files through
Flutter's `--dart-define-from-file` with these keys.

- `GYMLOG_BACKEND` set to `firebase`
- `GYMLOG_FIREBASE_PROJECT_ID`, `GYMLOG_FIREBASE_APP_ID`,
  `GYMLOG_FIREBASE_SENDER_ID`, `GYMLOG_FIREBASE_API_KEY`
- `GYMLOG_FIREBASE_AUTH_DOMAIN` for Web

Never use service-account credentials or other privileged secrets as client
configuration.

### Configured pilot artifact delivery (builds verified)

Keep the existing ordinary workflows separate. The signed Android dispatch
defaults to local-only; Firebase mode requires an explicit increasing
versionCode (greater than the tested baseline 4), a protected
`GYMLOG_ANDROID_PILOT_FIREBASE_JSON` client configuration, and a public
recipient certificate. A separate main-only manual Web pilot workflow uses
the independently protected `gymlog-firebase-web` environment and
`GYMLOG_WEB_PILOT_FIREBASE_JSON`; never grant this workflow signing secrets.
Both secrets contain only the exact Dart define keys above. No service-account
or administrative credential belongs in either. Before dispatching, an owner
must approve the configuration setup, create and review the Web environment
with a main-only policy, and approve each protected run. Confirm the recipient
certificate fingerprint and corresponding private key in a private authorized
workspace; do not generate or store the private delivery key in CI or Git.

Run `python3 tool/test_pilot_delivery.py` with OpenSSL 3 before approving
these workflows; it uses only disposable synthetic configurations and keys.
The configured APK retains the approved persistent signer and is verified
before encryption. Both configured builds encrypt only the build artifact
with OpenSSL CMS authenticated AES-256-GCM using the explicitly supplied
public X.509 recipient certificate (base64 DER). Only the ciphertext is
uploaded with one-day retention. The recipient decrypts outside GitHub,
checks the APK signature and manifest, and delivers or serves the configured
build privately. A public encrypted artifact is not an owner signing-key
backup, and no signing material is exported by either build. Verify
end-to-end artifact decryption and the configured app's runtime behavior
before claiming success. Use a disposable synthetic Firebase account; active
drafts and local-only history do not synchronize.

On 2026-12-26 the owner-approved [Web pilot](https://github.com/matijaburic/gymlog/actions/runs/51862632441)
and [signed Android +5 pilot](https://github.com/matijaburic/gymlog/actions/runs/51863258380)
passed formatting, analysis, all 48 Flutter tests, encryption and upload.
The coordinator verified both encrypted ZIP digests, independently decrypted
both builds in a private workspace, checked the extracted Web bundle and the
APK's exact approved signer, package and versionCode 5, and privately delivered
the configured APK. No test identity, admission or live recovery is claimed.
The authorized Phase 4B operator must test the actual rules, index behavior,
verified recovery in both directions, configured-app upgrade continuity and
owner-held signing-key backup before using real data or authorizing Phase 5.

The remote copy provides device-loss recovery for server-confirmed completed
workouts. Active drafts and pending workouts can be lost when an Android app
is uninstalled or when the browser clears or evicts site data. A changed Web
origin also opens different storage. The remote copy does not recover
administrative deletions or guarantee access during outages and does not
replace a restore-tested backup.

## Phase 4A verification status

The coordinator verified the original draft PR candidate `77aba0c` using
SHA-256-verified Flutter 3.50.4 and Dart 3.14.4. Enforced lockfile resolution
and all 44 Flutter tests passed. Locked `npm ci` and all six Firestore
Security Rules tests passed on the actual Firestore emulator. The Android
workflow run [51806536536](https://github.com/matijaburic/gymlog/actions/runs/51806536536)
stopped at the official format check before analysis, tests or build.
The follow-up addresses the reported formatting and analyzer diagnostics,
excludes the installed Firebase CLI dependencies from Dart analysis, and
adds app-level regression tests for the voluntary account-transition races.
The coordinator corrected the non-const transition banner and removed the
Riverpod circular dependency by capturing the controller before entering the
account-transition barrier. On the corrected candidate, official formatting
checked 41 files without changes, lockfile resolution and static analysis
passed, and all 48 Flutter tests passed, including the four account-transition
widget tests. The Firestore rules and emulator test files are unchanged from
the six passing rule tests. The separate [Web release build](https://github.com/matijaburic/gymlog/actions/runs/51809684826)
passed on `ccabc8ad`. The Android build initially hit upstream AGP 9.3.1
JDK 17 lint issue [522845800](https://developer.android.com/build/releases/agp-9-3-0-release-notes#fixed-issues).
AGP 9.3.2 fixes that issue without disabling lint or changing JDK; the
[Android release build](https://github.com/matijaburic/gymlog/actions/runs/51810826268)
passed on `ecb16106` with clean analysis and all 48 tests. The only code
change between the two tested commits is the Android-specific AGP patch.
The owner performed a manual Android smoke test on 2026-12-25 with the
0.3.0+3 test APK: entering a workout, reopening the app and completing a workout
into history worked. Installation required uninstalling the previous debug-signed
APK, so the prior test workout was no longer present. This does not verify
in-place migration or signing continuity. The remaining device and live
recovery gates below are still pending.

Cloud separately exercised the SQLite migration and rollback SQL with
synthetic rows, and verified login, email verification and password-reset
code issuance through the Auth Emulator REST API. Those checks covered
the SQL schema and REST surface. Flutter and the Android toolchain were
unavailable in Cloud, where the official Flutter SDK download returned 403.

Android-to-fresh-Web recovery and the reverse direction, Web same-origin
migration and stale tabs, offline edit/restart/reconnect, device
account-switch isolation, actual store migration/rollback and persistent
signing fail-safe/continuity still require runtime evidence. Keep the
manual Android and Web workflows separate and use synthetic data.

## Phase 5 health-record compatibility (proposed, issue #27)

Body and fitness assessments are not workouts. They use strict schema v1
records in the disjoint local scope `health-v1:local-only` or
`health-v1:` + the same JSON environment/project/UID key used by account
isolation. Both platform stores already transactionally isolate all row
operations by scope. No SQLite/IndexedDB schema change beyond the existing
v4 barrier is needed; old workout readers never query this namespace.
Record IDs are random 32-hex, immutable; retried identical local saves are
idempotent and a conflicting ID never overwrites a prior record. A health
record cannot be decoded as or uploaded to a workout collection, nor can
health data appear in workout history or prefill. Local device records do
not automatically move to an account.

Cloud collection `users/{uid}/healthRecords/{id}` has a strict separate
schemaVersion=1 envelope, type-specific exact flat keys, date-only ISO
calendar string, recorded values/units, explicit ownerUid and server
timestamp. Clients validate calendar validity, finite nonnegative numbers,
percentage bounds, nullable fields and explicit unit pairs; rules validate
types, key allowlists, owner identity, admission, capability and immutable
create. Dates are local calendar dates, never translated into a different
day by timezone. Same-day measurement order is unknown, so changes for
equal-date records are not inferred. VO₂max source (measured/estimated)
is nullable, and different sources and visceral scales are not compared.

Admin-only `healthRecords == true` on the existing verified owner
admission is needed for both health reads and writes. Until rules/index
review and explicitly authorized deployment and flag enablement, **do not
set it**. The client checks the capability before any new collection
access, so a pre-deployment server safely keeps local account health rows
pending without blocking workout sync. A paused capability also pauses
health recovery until re-enabled, keeping existing local rows intact.
A malformed pending local payload (including a mismatched record ID) is
retained byte-for-byte, marked rejected, and skipped during upload so valid
pending data and remote recovery continue. A malformed local payload with a
valid remote record at the same ID is retained as a conflict, not replaced.
No malformed record is repeatedly uploaded or allowed to block unrelated rows.

Server-created records are immutable; retried uploads check equivalent
content in a transaction; conflicts preserve local bytes and are excluded
from charts. Invalid remote records are flagged, not fabricated or
overwritten. Pages are bounded to 50 and ties use document ordering.
A fresh, enabled account recovers only its own records, without exposing
them to another activation. Offline local saves, reopen, explicit retry,
foreground resume and save trigger health sync; signed-out or revoked
access stops work and hides the old view.

Before rollout, independently review the exact schema and rules, run
synthetic emulator authorization checks and actual IndexedDB/browser and
Android signed-upgrade tests, then separately approve deployment, flags
and cross-device health recovery. No real measurements, assessments,
workout history, credentials or sensitive exports may enter the public
repository, CI logs or artifacts. No trainer/client access is permitted
until a separately designed and approved future permission model.

## Completed-workout deletion rollout (issue #39, proposed)

- Reader barrier 5 (Android SQLite/Web IndexedDB) changes metadata only; no
  schema-4 row rewrite. Existing v1 migration remains transactional. Never
  downgrade readers after opening schema 5. Existing health namespaces and
  cloud schemas v1/v2/v3 are unaffected.
- `workouts/{id}` schema 4 deletion marker is minimal: `schemaVersion`,
  `ownerUid`, `id`, original `completedAtMs`, `serverDeletedAt`. The original
  workout content is removed by a full replacement transaction, not a merge.
  Firebase rules allow only admitted verified owners with `workoutDeletion`
  capability to create a marker or replace a v1/v2/v3 workout of the same ID
  and completion time. No client can update/delete the marker or recreate
  a normal workout over it. Existing marker reads are admission-gated, not
  deletion-capability-gated. No new collection, composite index or service.
- Local-only: replace the exact selected completed row with null payload and
  `deleted` state. Configured account: transactionally persist
  `deletionPending` and hide its original bytes from workout views. Retain
  those bytes until confirmed so the remote transaction can compare exact
  content; network loss or a paused flag leaves a durable visible pending
  count. Existing valid marker acknowledges the same intent even when the
  flag is off. On acknowledgment replace the pending row with `deleted` and
  null payload. If an authoritative marker arrives for previously conflicting,
  unconfirmed or malformed local bytes, quarantine those exact bytes in a
  hidden terminal state instead of erasing or restoring them. The original
  deletion intent must pass strict canonical local/domain validation before any remote
  operation (missing or extra fields are never normalized into a deletion; current cloud payload-size and set-count limits do not block legitimate legacy deletion).
  If remote content differs or is invalid, reject the request,
  retain the original in conflict state, and clearly report that deletion
  failed. Do not blindly retry destructive remote conflicts. A local pending
  or confirmed marker wins over stale normal recovery pages or stale upload
  acknowledgments. An unreadable local payload with a valid remote counterpart
  is preserved as a local-invalid conflict, excluded from normal history and
  reference reads; reconciliation continues for all other rows in that page.
  The other account's ID space is never touched.
- Ship the new reader first, verify local upgrades and use synthetic
  multi-device emulator/recovery tests. Older readers cannot understand the
  cloud marker and may retain old local history; they cannot resurrect cloud
  content. Upgrade all active readers for a pilot account before enabling
  the administrator-only `workoutDeletion` flag. Separately approve rule
  deployment (flag absent/default false), synthetic live acceptance and the
  account's enablement. Pause by setting flag false; existing deletions still
  reconcile, pending new deletions remain hidden with status; do not remove
  markers or roll back the reader. Retain markers permanently to prevent
  resurrection. This removes app-visible content, not a promise of forensic
  deletion from storage media or service backups. Never test with real data.

## Completed workout corrections (#44, proposed; rollout disabled)

- Local SQLite/IndexedDB reader version 6 is metadata-only. It introduces
  `editPending` and terminal `editConflict` states. Old readers must fail
  closed on the upgraded device database, not rewrite newer rows. Existing
  integer, fractional, advanced and deletion payloads remain unchanged.
- Local-only edits replace exactly one existing completed row via compare and
  swap, retaining its original workout ID, start/end timestamps and a full
  unmodified original snapshot. The current revision is explicit, monotonic
  and does not change the date. Active drafts occupy a separate unchanged slot.
- Account edits atomically retain the exact prior serialized payload and
  proposed payload in an account-local edit intent; no automatic retry after
  conflict. A remote counterpart, when valid, is retained separately and
  displayed with a conflict warning; proposals are excluded from trusted
  reference history and chart calculations. Tombstones dominate every edit
  state. Explicit user resolution of a terminal conflict is future work.
- Wire schema 5 has owner/id/completedAtMs/revision/current/original and
  server-managed created/edited timestamps. Nested current and original are
  strict existing schema 1–3 content (no server timestamps); they must share
  identity/date. The immutable original is captured once. Revised content is
  bounded to a combined 512 KiB, avoiding Firestore's document limit. The
  adapter transacts against the exact prior version, or creates revision 1
  only for a locally pending original which has not uploaded. An identical
  revision is an idempotent acknowledgment. A remote missing confirmed row,
  mismatch or invalid remote row is a terminal conflict, never overwritten.
  Normal upload remains create-only; a lost acknowledgment retry can meet a
  newer edited descendant. Ordinary upload conflicts trigger recovery even
  during an upload-only sync; the local conflict may be healed only by a
  strictly validated schema-5 record whose immutable original exactly matches
  the retained canonical unedited workout. Divergent originals, deletion
  conflicts and edit conflicts remain terminal. The current measurement gates still
  apply. The schema 4 deletion transition can follow a valid schema 5 record.
- Ship compatible readers first and upgrade every pilot device. Older cloud
  readers cannot interpret schema 5 and may retain their stored original;
  they cannot overwrite the revision. Deploy reviewed rules only with the
  separate `workoutEditing` administrator-only flag absent/default false.
  Synthetic multi-device acceptance, capability enablement and release all
  require explicit approval. Pausing the flag permits recovery and idempotent
  acknowledgment but blocks further writes. Do not remove historical original
  snapshots or downgrade a local reader. No live rule deployment, account flag,
  owner-data modification or release is authorized by this proposed feature.

## Phase 6 private trainer roster (proposed issue #47)

Trainer self-selection and client roster are a separate online-only pilot
candidate. Existing verified-owner admission and local workout recovery
remain unchanged. The new `syncAccess/{uid}.trainerRoster` capability
defaults to absent/false. Role and client documents use distinct private
paths; no account linking, personal workouts or health records are shared
by this slice. See [the trainer/client architecture](TRAINER_CLIENTS.md)
for exact rollout, revision handling, and subsequent scoped offline
storage/consent design. Deploy rules and enable the gate only after owner
approval and synthetic cross-account tests; pause the gate without deleting
the private roster. Do not downgrade any existing workout reader.

### Phase 6B candidate – coaching scope recovery

Each unlinked coaching subject uses a distinct workout and health scope
(see [TRAINER_CLIENTS.md](TRAINER_CLIENTS.md#phase-6b-candidate--unlinked-coaching-workspaces-51)).
Open/reopen requires live admission, exact trainer role, active client,
immutable unlinked subject ACL, and separate default-off coaching gate.
Existing personal keys and wire rules remain intact. Private roster contacts
and notes remain outside coaching history. Pending local records are not
deleted if server access is revoked or the active account changes. Resume
only after successful live authorization of that exact subject. Do not
reuse prelinked cache for linked-client access until the explicit consent
and revocation design is implemented and independently reviewed.

When admission refresh or a server denial closes an already active workspace,
visibility and remote access stop immediately, but the retired controller
drains only previously accepted local draft snapshots to its original scoped
store. Reopening that same scope waits for the drain; a failed write blocks
reopen rather than discarding accepted input. A denial of a different client
cannot revoke the current subject.

Pending and failed retired saves are tracked independently of the visible
workspace. All tabs show a generic warning to the original signed-in
actor only, including after returning to personal workouts. Retry drains
only that actor's original local stores and never reauthorizes remote access
or displays a retired subject. Reopening derives the exact scope key and
settles its local writes **before** the live authorization transaction, so
a permission change during storage waiting cannot activate stale access.

### Phase 6D candidate — linked subject compatibility and recovery

Linking changes only the stable subject ACL to schema 2 and adds atomic
invitation/receipt metadata; no workout IDs, local trainer storage keys or
original authors are migrated. Existing trainer drafts and completed
pending writes remain in the same scope. The compatible trainer reader
requires fresh linked authorization; old readers fail closed on reopening.
A client never imports shared history into their own personal repository.
Read only from the server with the exact current account and link, and
clear shared in-memory presentation when it is not authorized. The
client's explicit revoke keeps synced authorized history readable for that
client but denies subsequent trainer reads and writes. Pending unuploaded
trainer records remain locally protected rather than being silently lost;
no offline shared-client caching or retroactive deletion of earlier
trainer offline copies is promised. Enable only reviewed compatible readers
and default-off coachingLink flags after owner approval.
