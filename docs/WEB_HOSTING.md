# Phase 7A: static Hosting and cross-platform acceptance

Status: preparation only, issue [#65](https://github.com/matijaburic/gymlog/issues/65).
No live or preview publication, billing activation, rule change or new APK is
part of this candidate. The existing Spark project and protected build inputs
remain unchanged. Do not use a production account in local tests.

## Hosting boundary

`firebase.hosting.json` is intentionally separate from `firebase.json`. It
serves only `build/web`, excludes hidden files, dependencies and source maps,
and rewrites unknown paths to the Croatian SPA. Static artifacts are
revalidated rather than blindly long-cached; security headers prevent framing
and MIME sniffing. The existing Flutter manifest, root base URL and app shell
remain unchanged. Flutter 3.50.4 emits an unregistering service-worker stub;
loaded-app offline logging is supported by local stores, but this build does
not promise offline cold launch. No new service-worker caching was introduced. Do not deploy from a repository root or use `firebase init`
to rewrite the existing rules, indexes, environment secrets or project aliases.
See [Hosting configuration](https://firebase.google.com/docs/hosting/full-config)
and [local testing](https://firebase.google.com/docs/hosting/test-preview-deploy).

A Hosting URL serves **public static assets**, not a private website. Client
Firebase options compiled into JavaScript can be inspected by anyone; they are
not authorization or admin credentials. No private exports, keys, user records,
server account credentials or configuration source files belong in the static
bundle. Hosting storage and transfer quotas are project-wide; Spark does not bill
overage and may disable Hosting at the limit. See [official quotas](https://firebase.google.com/docs/hosting/usage-quotas-pricing).
Before approval, check the project is still Spark, the intended default
Hosting site and exact expected origin, storage/transfer allowance, authorized
Auth domains and API restrictions. Leave existing sign-in, email verification,
closed `syncAccess` admission, verified ownership and scoped Firestore rules
unchanged. Do not add a preview origin or expand domains without review.

## Local synthetic acceptance

Use the locked Firebase CLI under `firebase-tests` and the official stable
Flutter SDK from the project. Build **emulator** mode only for local testing;
never publish it. Run the existing native Flutter, browser and rule suites.

```sh
flutter pub get --enforce-lockfile
python3 tool/test_hosting_bundle.py
python3 tool/test_pilot_delivery.py
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub --platform chrome test/workout_store_web_test.dart test/completed_workout_edit_test.dart
(cd firebase-tests && npm ci && npm test)
flutter build web --release --no-pub --no-web-resources-cdn --dart-define=GYMLOG_BACKEND=emulator
# Flutter includes generated source maps; do not serve them.
find build/web -type f -name '*.map' -delete
rm -f build/web/.last_build_id
python3 tool/verify_hosting_bundle.py build/web
# Terminal 1: strictly demo-only Auth + Firestore
(cd firebase-tests && npm run emulators)
# Terminal 2: synthetic seed
(cd firebase-tests && npm run seed -- --phase7)
# Terminal 3: Hosting emulator only; no real project
firebase-tests/node_modules/.bin/firebase emulators:start --only hosting --project demo-gymlog --config firebase.hosting.json
```

Use the hosting emulator URL printed by the CLI. Configure only loopback
connections (`127.0.0.1`; Android emulator uses `10.0.2.2`). Use a separate
browser profile for synthetic work and isolated Android emulator with debug
signer/package. **Do not uninstall, overwrite or clear the owner's phone/browser.**
For each test record save synthetic IDs, record status, source/target browser
or Android client, count, actual measurements and whether server confirmation
was observed. A Web build or mocked repository test is not a real cross-device
sync result. On a host without Android, record that Android↔Web remains pending.

| Acceptance scenario | Expected result |
| --- | --- |
| Android personal → fresh Web profile → new Android profile | same ID, date, multi-set order, fractional reps/units and confirmed history both directions, no duplicates |
| Trainer → selected client A on second client installation | same authorized workout, custom exercise identity, body/fitness records; client B and trainer's personal history unchanged |
| New custom exercise | exact catalog ID recovered for trainer actor; other actor cannot read private metadata |
| Offline save and reconnect | local pending survives restart; server confirmation only after sync; remote loss/recovery handled without fake records |
| Concurrent account switch/revoke | pending old account writes cannot reach next account, no late old-account data in UI |
| Unverified/unadmitted | no protected history or catalog access; local-only fallback remains explicit |
| PWA | Croatian UI at narrow and desktop sizes, manifest and icons loaded, independent browser origin storage; check loaded-app offline behavior and separately report offline cold-start behavior |

## Independent signing recovery gate

A successful signed CI run proves possession by CI, not an independent backup.
After the owner identifies an authorized offline copy separate from GitHub,
verify it locally on an authorized device using `keytool -list -v -keystore
<owner-held-copy>` (password entered only in the trusted local prompt). Compare
its certificate SHA-256 with the protected workflow's expected public signer
and the verified +16 APK; ensure it has a `PrivateKeyEntry`, not just a public
certificate. Then use an ephemeral throwaway unsigned synthetic artifact and
an owner-held explicit signing trial; verify its signer and delete the test
artifact, not the backup. Never transfer passwords, private key bytes or
keystore into this public repo or CI logs. Record only pass/fail, public
fingerprint and date in the release evidence. If access or possession cannot
be demonstrated, keep this gate open. Do not manufacture a new key or reset
existing installations.

## Prepare and publish only after approval

Keep ordinary Web and signed Android workflows independent. The existing
protected main-only Web pilot job creates an encrypted configured build without
publishing. For production Hosting, first request owner approval for that
protected build if needed. Pass the explicitly reviewed `build_number` (16
for the +16 source baseline); never hard-code a new version or publish it
without approval. Verify `version.json` from the exact decrypted build. Privately decrypt its authenticated artifact in a
clean `build/web`, strip generated `.map` files as above, record exact commit, encrypted artifact digest and the
`verify_hosting_bundle.py` manifest digest. The verifier accepts only expected
Flutter JS output and declared assets, rejects unexpected JSON/exports, and is
not a substitute for inspecting compiled content; review contents and ensure the
configured app is Firebase mode for the exact approved project (not emulator
or local mode). Do not upload decrypted assets to a public Actions artifact.

Only after the owner separately authorizes publication of that exact build,
use the existing project and explicit narrow command on the verified bundle:

```sh
# POST-APPROVAL ONLY; do not run during Phase 7A preparation.
# Substitute the verified EXISTING project ID, never a new project.
firebase-tests/node_modules/.bin/firebase deploy --only hosting --project "$APPROVED_EXISTING_PROJECT" --config firebase.hosting.json
```

Verify the deployed default site's HTTPS origin/headers, static manifest,
actual version/build provenance, email/password flow and closed-pilot gating.
Never test by editing existing real records. A preview channel is also a
publication, so do not create one without explicit authorization. If
publication fails, stop and inspect or request specific rollback approval;
never deploy rules, indexes, Functions or a broader resource set to fix Hosting.

## Candidate verification (2026-12-29)

- Verified SDK archive SHA-256 against the official Flutter release manifest;
  Flutter 3.50.4, Dart 3.14.4. Lockfile, formatting, analysis, 188 native
  Flutter tests, 15 actual Firestore emulator rules tests, four bundle checks
  and two encrypted artifact checks passed locally.
- Built the real Flutter Web JS candidate from the unchanged +16 application
  source in emulator mode (no production config). After removing generated
  source map and `.last_build_id`, 42 static files / 44,146,705 bytes, manifest
  SHA-256 `a7f7e9020d008a09eec1f66ded7d3e593e6ff0598e14f76b87b251138e61c23a`.
  The compiler reported a Wasm dry-run warning; no Wasm claim is made. Local
  Hosting emulator root and SPA fallback matched, manifest loaded, HTTP 200
  and all four configured headers checked. Never publish this emulator build.
- The +16 APK still verifies against the approved public certificate; this is
  **not** independent backup possession. The backup recovery gate remains open.
- The local Chromium executable was missing; official Chrome for Testing
  was installed but process creation failed on the host's socket restriction,
  including one permitted escalation. Actual browser acceptance and the new
  `phase7_acceptance` opt-in manual Web workflow are distinct from these local
  results. The new browser test uses actual Flutter SDK adapters and two fresh
  IndexedDB stores with demo-only Auth/Firestore, personal and coaching
  history, fractional repetitions, custom definitions, health and account
  separation; it does not pretend to be a physical Android↔Web device test.
  Android-to-Web and reverse physical-device acceptance, independent key
  backup and production origin verification remain explicit release gates.

## Supplemental Android-emulator acceptance (draft validation only)

The separate opt-in public `Build Web` job `phase7_android_web=true` runs
a disposable, debug-only Android emulator (KVM, API 35) and real Chrome
against one fresh **demo-gymlog** Auth/Firestore emulator. This is not a
production Android APK release: no signing secret, upload or deployment is
used. Three sequential stages exercise actual Android SQLite and Web
IndexedDB with fresh scopes: Android creates synthetic personal/coaching
workouts and body records, Chrome recovers and creates reverse records,
Android recovers both sets. Fractional repetitions, original IDs, weight,
rest, custom catalog identity, client B isolation and account B denial are
asserted. Actual Firestore network disable/enable surrounds local pending
writes. The test job cannot operate a physical phone; owner acceptance
remains separate. Record actual CI outcome, not a conditional success claim.

### Release dependency isolation

The native integration test plugin is not part of the production package
manifest/lock. The opt-in disposable debug acceptance job materializes the
reviewed identical test fixture and the locked test-only dependency overlay
with `tool/prepare_phase7_android_test.py`; ordinary releases check that the
overlay adds only the six integration dependencies and that the production
lock is unchanged. The real emulator test assertions and sequence remain
unchanged. This prevents a generated Java release registrant from referencing
a debug-only plugin excluded by Android Gradle.
